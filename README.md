# ADM for iOS — مدير تحميل كامل (مشروع IPA)

تطبيق تحميل متعدد الاتصالات شبيه بـ **ADM (Advanced Download Manager)** لأندرويد،
مكتوب بـ SwiftUI خالص بدون أي مكتبات خارجية، وجاهز للبناء إلى IPA.

---

## المميزات

| الميزة | التفاصيل |
|---|---|
| **تحميل متعدد الاتصالات** | 1–16 اتصال متوازي لكل ملف عبر `Range: bytes=` |
| **استئناف كامل** | إيقاف/استكمال من نفس البايت — التقدّم محفوظ لكل مقطع |
| **طابور تحميل** | حد أقصى للتحميلات المتزامنة (1–8) مع جدولة تلقائية |
| **سرعة ووقت متبقّي** | حساب مباشر + متوسط متحرك |
| **كشف تلقائي** | HEAD ثم fallback إلى `GET Range: 0-0` لاستخراج الحجم والاسم |
| **اسم من السيرفر** | قراءة `Content-Disposition` (بما فيه `filename*=UTF-8''`) |
| **هيدرز مخصّصة** | Cookie / Referer / Authorization / أي هيدر — ضروري للمواقع المحمية |
| **متصفّح مدمج** | WKWebView يلتقط أي رابط ملف غير قابل للعرض ويحوّله لتحميل |
| **إدارة الملفات** | الملفات في `Documents/ADM`، ظاهرة في تطبيق Files، ومشاركة عبر Share Sheet |
| **وضع Wi-Fi فقط** | منع التحميل على بيانات الموبايل |
| **استعادة الحالة** | قائمة التحميلات والتقدّم تُحفظ وتُستعاد بعد إغلاق التطبيق |
| **مؤشرات المقاطع** | شبكة تُظهر تقدّم كل مقطع على حدة |

## هيكل المشروع

```
ADMClone/
├── project.yml                  ← تعريف XcodeGen (بديل ملف .xcodeproj)
├── Sources/
│   ├── App.swift                ← نقطة الدخول + التبويبات
│   ├── Models.swift             ← النماذج + التخزين + التنسيق
│   ├── Engine.swift             ← محرّك التحميل (القلب)
│   └── Views.swift              ← الواجهة + المتصفح
├── .github/workflows/build-ipa.yml   ← بناء تلقائي على GitHub → IPA
├── build-ipa.sh                 ← بناء محلي على ماك
└── README.md
```

---

## كيف تحصل على الـ IPA — بدون ماك

GitHub بيوفّر لك سيرفر macOS مجاني. الفكرة: ترفع المشروع على GitHub، والـ
workflow يبنيه ويطلّعلك `ADM-unsigned.ipa` جاهز للتوقيع.

### الخطوات (10 دقايق)

```bash
# 1) على جهازك — أنشئ مستودع جديد على GitHub باسم adm-ios (فاضي)

# 2) من مجلد المشروع
cd ADMClone
git init
git add .
git commit -m "ADM for iOS"

# 3) اربط بالمستودع (غيّر USERNAME)
git branch -M main
git remote add origin https://github.com/USERNAME/adm-ios.git
git push -u origin main
```

4. افتح المستودع على GitHub → تاب **Actions**
5. هتلاقي run اسمه **Build IPA** بدأ تلقائيًا → استنى 3–6 دقايق
6. اضغط على الـ run → تحت **Artifacts** → نزّل **ADM-unsigned-ipa**
7. فك الضغط → `ADM-unsigned.ipa`

> لو الـ Actions متعطّلة: Settings → Actions → General → Allow all actions.

### البديل: بناء محلي على ماك

```bash
brew install xcodegen
cd ADMClone
./build-ipa.sh
# الناتج: ADM-unsigned.ipa
```

### البديل الثالث: Xcode مباشرة

```bash
brew install xcodegen && xcodegen generate
open ADMClone.xcodeproj
# اختار جهازك → Signing & Capabilities → فريقك → Run
```

---

## التثبيت على الآيفون

الـ IPA الناتج **غير موقّع**. لازم توقّعه:

| الطريقة | الخطوات |
|---|---|
| **FlareStore** (عندك اشتراك) | ارفع `ADM-unsigned.ipa` → وقّعه → نزّله على الجهاز |
| **ESign / Feather** | افتح الـ IPA → Sign → اختار شهادة → Install |
| **Sideloadly** (كمبيوتر) | اسحب الـ IPA → Apple ID → Start |
| **AltStore** | نفس الفكرة، تجديد كل 7 أيام |

بعد التثبيت أول مرة: **Settings → General → VPN & Device Management → Trust**.

---

## طريقة الاستخدام

### إضافة تحميل
1. تاب **Downloads** → زر **+**
2. الصق الرابط (أو زر **Paste from clipboard**)
3. اختياري: اسم الملف، عدد الاتصالات، هيدرز
4. **Start**

### من المتصفح
1. تاب **Browser** → اكتب العنوان
2. لما تلاقي رابط ملف (mp4 / zip / pdf…) هيظهرلك تنبيه **Download this file?**
3. **Download** → يبدأ فورًا

### التحكم
- **اسحب الصف** يسار → Delete / Pause / Resume
- **اضغط الصف** → تفاصيل: مقاطع، سرعة، ETA، هيدرز، مشاركة الملف

### الوصول للملفات
- تطبيق **Files** → **On My iPhone** → **ADM**
- أو من صفحة التفاصيل → **Share / Save to Files**

---

## ملاحظات تقنية مهمة

### 1) الخلفية (Background)
iOS بيوقف التطبيق بعد ~30 ثانية في الخلفية. التطبيق بيحفظ التقدّم فورًا،
فأول ما ترجع يكمّل من نفس النقطة. التحميل المستمر في الخلفية يحتاج
`URLSession` من نوع `background` + entitlement خاص — مضاف في `Info.plist`
كـ `UIBackgroundModes` لكن بعض طرق التوقيع بتشيله.

### 2) السيرفرات التي لا تدعم Range
التطبيق بيكتشف ده تلقائيًا:
- `Accept-Ranges: bytes` موجود → تحميل متعدد
- غير موجود → اتصال واحد
- السيرفر يتجاهل Range ويرجّع 200 → يوقف ويقول
  `Server ignored range request` بدل ما يفسد الملف

### 3) HTTP غير مشفّر
`NSAllowsArbitraryLoads = true` مفعّل عشان يقبل روابط `http://` القديمة.

### 4) Bundle ID
`com.admclone.app` — غيّره من `project.yml` قبل البناء لو تحب:
```yaml
PRODUCT_BUNDLE_IDENTIFIER: com.yourname.adm
```
> لو غيّرته بعد التوقيع بـ FlareStore، لازم تعيد التوقيع.

### 5) الذاكرة
الكتابة مباشرة على القرص عبر `FileHandle.seek(toOffset:)` — مفيش تحميل
كامل للملف في الرام، فملفات 4 GB+ تشتغل عادي.

---

## استكشاف الأخطاء

| المشكلة | السبب / الحل |
|---|---|
| البناء فشل: `xcodegen: command not found` | `brew install xcodegen` |
| `No such module 'Network'` | تأكد إن الـ SDK iOS وليس macOS |
| التطبيق يفتح ويقفل فورًا | التوقيع ناقص أو bundle id متعارض — أعد التوقيع |
| التحميل يقف عند 0% | الموقع محمي → أضف `Referer` و`Cookie` في الهيدرز |
| `Server ignored range request` | السيرفر لا يدعم التجزئة → قلّل الاتصالات لـ 1 |
| الملف ناقص الحجم | مساحة غير كافية — شوف Settings → Storage |
| لا يظهر في Files | `UIFileSharingEnabled` لازم يكون true (موجود) |

---

## الترخيص

كود المشروع لك — استخدمه وعدّله كما تريد.
