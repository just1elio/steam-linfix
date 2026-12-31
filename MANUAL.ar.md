# التثبيت اليدوي

إذا ما تبي مثبت. المتطلبات هي نفسها اللي في [الشرح](README.ar.md).

## التثبيت

1. قفل ستيم.
2. نزّل هذا الملف من [آخر إصدار](https://github.com/just1elio/steam-linfix/releases/latest):

```
Steam-LinFix-manual.tar.gz
```

3. فك الضغط داخل هذا المجلد:

```
~/.local/share
```

المجلد اللي فوقه مخفي، فإذا ما شفته اضغط في مدير الملفات:

```
Ctrl+H
```

المفروض يطلع عندك هالملف، ولا تغير اسم المجلد:

```
~/.local/share/fixextras/backend/main.lua
```

إذا برنامج فك الضغط شال صلاحية التشغيل من محرّك Rust، رجّعها بهالأمر.

```bash
chmod +x ~/.local/share/fixextras/defaults/linfix
```

4. انسخ هذا الملف احتياط، ثم افتح الأصلي بمحرر نصوص:

```
~/.local/share/SLSsteam/path/steam
```

5. دور على هذا السطر:

```bash
LUMEN_BACKEND_DIR="$LUMEN_DIR/luatools/backend" \
```

وبدله بهذا، واترك المسافات اللي قبله والعلامة اللي في آخره:

```bash
LUMEN_BACKEND_DIR="$([ -f "$HOME/.local/share/fixextras/backend/main.lua" ] && echo "$HOME/.local/share/fixextras/backend" || echo "$LUMEN_DIR/luatools/backend")" \
```

6. سجل خروج من حسابك في الجهاز وادخل مرة ثانية، وبعدها افتح ستيم.

## ما ظهر المربع؟

تأكد إن هالثنتين داخل مجلد الإضافة روابط:

```
public
plugin.json
```

بعض برامج فك الضغط ما تسويها، وهالأمرين يسوونها:

```bash
ln -sfn ../Lumen/luatools/public ~/.local/share/fixextras/public
```

```bash
ln -sfn ../Lumen/luatools/plugin.json ~/.local/share/fixextras/plugin.json
```

وإذا تحدث slsteam-moon يرجع ملف التشغيل مثل أول، فعيد الخطوة 4 و 5.

## الإزالة

**شل الإصلاح من كل ألعابك أول.** بعدها قفل ستيم، ورجع السطر الأصلي، وامسح مجلد الإضافة. وترى هذا يمسح إعداداتك ونسخ ملفات الألعاب الاحتياطية.
