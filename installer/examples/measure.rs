// Run after bash build.sh with cargo run --release --example measure.
// Only the native process and one launch-options request are measured.
use anyhow::{ensure, Result};
use serde_json::json;
use std::{
    fs,
    io::Write,
    process::{Command, Stdio},
    time::Instant,
};
fn main() -> Result<()> {
    // cargo run may exec this process with compiler children in its accounting.
    // Use a fresh process so RUSAGE_CHILDREN includes only the measured engine.
    if std::env::args().nth(1).as_deref() != Some("--sample") {
        ensure!(
            Command::new(std::env::current_exe()?)
                .arg("--sample")
                .status()?
                .success(),
            "Measurement failed"
        );
        return Ok(());
    }
    let binary = std::env::current_exe()?
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .join("steam-linfix");
    let tmp = tempfile::tempdir()?;
    let request = serde_json::to_vec(
        &json!({"op":"merge","root":tmp.path(),"defaults":tmp.path(),
    "args":["gamemoderun %command% -windowed","LD_AUDIT=./fix.so %command%"]}),
    )?;
    let mut times = Vec::new();
    for i in 0..32 {
        let start = Instant::now();
        let mut child = Command::new(&binary)
            .arg("rpc")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        child.stdin.take().unwrap().write_all(&request)?;
        let out = child.wait_with_output()?;
        let elapsed = start.elapsed();
        let reply: serde_json::Value = serde_json::from_slice(&out.stdout)?;
        ensure!(
            out.status.success()
                && reply["value"][0] == "LD_AUDIT=./fix.so gamemoderun %command% -windowed",
            "Merge failed"
        );
        if i > 0 {
            times.push(elapsed)
        }
    }
    times.sort();
    let mut usage = std::mem::MaybeUninit::uninit();
    // SAFETY: getrusage initializes the output structure on success.
    let peak = unsafe {
        ensure!(
            libc::getrusage(libc::RUSAGE_CHILDREN, usage.as_mut_ptr()) == 0,
            "getrusage failed"
        );
        usage.assume_init().ru_maxrss
    };
    println!(
        "Native binary: {} bytes. Median of 31 process launches + merge: {:?}. Peak RSS: {} KiB.",
        fs::metadata(binary)?.len(),
        times[15],
        peak
    );
    Ok(())
}
