# JBLite — جلبريك-لايت لـ iOS 27 (iPhone 17 Pro Max)

> **مفيش جلبريك حقيقي (kernel exploit / root) لـ A19 Pro على iOS 27.**
> JBLite بيستخدم **hotd0g** — ثغرة sandbox escape عامة بتشتغل على iOS 15.0 – 27.3 RC —
> عشان يديك أقصى صلاحيات ممكنة النهاردة على جهازك بدون root.

## اللي بيعمله

| الميزة | التفاصيل |
|---|---|
| **الوصول لبيانات كل التطبيقات** | `/private/var/mobile/Containers/Data/Application` |
| **الوصول للـ Media** | `/private/var/mobile/Media` (DCIM، التنزيلات) |
| **الوصول للـ Library** | `/private/var/mobile/Library` (Mail، Messages، Safari) |
| **مستعرض ملفات** | تنقّل، قراءة نصوص، محرّر نصوص مع حفظ، عرض hex |
| **قائمة التطبيقات** | bundle ID من `MCMMetadataIdentifier` لكل حاوية |
| **سجل** | كل خطوات الاتصال والمنح |

## اللي **مش** بيعمله

- ❌ root / كتابة على `/private/var/root` أو `/Applications`
- ❌ kernel read/write
- ❌ tweak injection في عمليات النظام
- ❌ تعديل ملفات root-owned

## المتطلبات

- iPhone 17 Pro Max (أو أي جهاز) على **iOS 15.0 – 27.3 RC** — إنت على 27.2.1 ✅
- **iCloud Drive مفعّل** (hotd0g بيستخدم iCloud Drive كـ FileProvider carrier)
- توقيع الـ IPA (FlareStore / ESign / Feather / AltStore / SideStore)

## البناء

### Codemagic (نفس مشروع adm-ios)

في Codemagic اختار workflow: **JBLite unsigned IPA** → Start new build → Artifacts → `JBLite-unsigned.ipa`.

### محليًا على ماك

```bash
brew install xcodegen
cd jblite/JBLite
xcodegen generate
./build-ipa.sh
```

## التثبيت

1. ارفع `JBLite-unsigned.ipa` على FlareStore → وقّعه → نزّله
2. افتح التطبيق → تاب **Access**
3. اضغط **Connect to VoiceShortcuts.xpc**
4. اضغط **Containers** / **Media** / **Library** لمنح الوصول
5. تاب **Files** أو **Apps** — تنقّل واقرأ/عدّل

## ملاحظات

- hotd0g ثغرة 0-day (أُبلغ عنها 24/07/2026 ونُشرت علنًا) — Apple ممكن تقفلها في 27.3+
  (الـ README بيقول 27.3 RC لسه شغالة). **متعملش تحديث iOS.**
- التطبيق مبني على PoC الرسمي لـ hotd0g (lostfnm) — رخصة **GPL-3.0**.
- الاستخدام على مسؤوليتك — تعديل ملفات تطبيقات ممكن يكسرها.

## الحقوق

- hotd0g — Simon Münch (lostfnm) — GPL-3.0
- JBLite — مبني على الـ PoC الرسمي
