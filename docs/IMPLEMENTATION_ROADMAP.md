# خطة تنفيذ NEXUS CRM

الخطة مبنية على وصف المشروع المرفق وتوضيحات المستخدم. التنفيذ مرحلي، وكل مرحلة تنتهي بدليل قابل للمراجعة قبل الانتقال لما بعدها. النسخة الأولى لموظف واحد وببيانات demo اصطناعية، والعمل سحابي عبر المتصفح دون تثبيت خدمات محلية. لا توجد مدة زمنية مفترضة.

**آخر تحديث:** 2026-11-27. أُنجزت مخرجات Phase 1 محليًا. لم تُقرأ لوحات Supabase أو Appsmith أو n8n؛ المستخدم يؤكد اتصال Facebook وTelegram في Chatwoot، لكن إعدادات الحساب وخطته لم تُفحص. حزمة UX/UI المرجعية ليست جزءًا من تطبيق CRM.

## الهدف والنطاق

إنشاء CRM داخلي لإدارة العملاء وجهات الاتصال وطلبات العملاء والطلبات والمهام والمحادثات، مع بوابة موظفين وأتمتة وتقارير.

**المكونات المقترحة:** Supabase/PostgreSQL، Appsmith، n8n، Chatwoot، GitHub خاص. خدمات الذكاء الاصطناعي خارج V1. المعمارية تطبيق CRM معياري واحد وقاعدة مركزية، مع workflows مستقلة في n8n؛ لا حاجة إلى microservices أو Kubernetes في الإصدار الأول.

## بوابات القرار قبل التنفيذ

- اعتماد قواعد الأعمال قبل كتابة migrations أو الواجهة. للـ demo نبدأ بمستخدم واحد بدور Owner؛ الأدوار الثلاثة الأخرى توسعة مستقبلية حتى يعتمدها المستخدم.
- اختيار طريقة آمنة لتمرير هوية كل مستخدم من Appsmith إلى API/Supabase. اتصال قاعدة بيانات واحد مشترك لا يكفي لإثبات RLS لكل موظف.
- العدد الحالي مستخدم واحد، وهو ضمن Appsmith Cloud Free؛ راجع `PLATFORM_COSTS.md` قبل تفعيل أي تجربة أو ميزة مدفوعة.
- تسجيل أسماء الخدمات السحابية ومواعيد انتهاء تجاربها قبل إنشاء الموارد أو بدء تجربة جديدة.
- تحديد هل المطلوب demo سحابي قصير أم تطبيق دائم؛ بعض الخدمات المطلوبة لا تملك خطة Cloud مجانية دائمة أو لا تدعم القنوات المطلوبة ضمن المجاني.
- حصر القنوات والتكاملات المطلوبة. المذكور حاليًا Facebook وTelegram؛ لا يُفترض إضافة WhatsApp أو AI إلى V1.

## مراحل التطوير

### Phase 0 — اكتشاف وتدقيق تقني

**المهام**

- `DISC-001` جرد المستودع المحلي وGitHub والملفات السابقة.
- `DISC-002` حصر مشاريع Supabase وAppsmith وn8n وChatwoot والـ workflows والتكاملات القائمة.
- `DISC-003` تدوين رحلة العمل الحالية: العملاء، Requests، Orders، المهام، المحادثات والاستثناءات.
- `DISC-004` توثيق القيود المعتمدة: موظف واحد، بيانات اصطناعية، cloud-first دون تثبيت محلي، وهدف الإتاحة وتواريخ التجارب.
- `DISC-005` فحص روابط الخدمات السحابية قراءةً فقط، وتسجيل التطبيقات والجداول والـ workflows والقنوات الظاهرة.
- `DISC-006` توثيق مصدر كل معلومة (لوحة مباشرة / ملف / إفادة المستخدم) وترك غير المتاح «غير متحقق».

**المخرجات:** `PROJECT_AUDIT.md`، `REPOSITORY_AUDIT.md`، `DATABASE_AUDIT.md`، `AUTOMATION_AUDIT.md`، `GAP_ANALYSIS.md`، `RISKS.md`، تحديث هذه الخطة.

**الحالة الحالية:** اكتمل الفحص المحلي الأولي. لا يوجد `.git` أو كود تطبيق CRM أو exports لـ n8n/Appsmith. أُنشئت منذ ذلك الحين وثائق Phase 1 وملفات Supabase migration وseed محليًا؛ لم تُطبق على أي مورد سحابي. مجلدا `workflows/` و`scripts/` تابعان لحزمة UX/UI. لا توجد تغييرات على الموارد السحابية.

**معيار الخروج:** تم توثيق الحالة المحلية والفجوات. تظل قراءة اللوحات السحابية مفتوحة جزئيًا حتى تتوفر جلسة قراءة أو exports غير سرية؛ هذا لا يمنع إعداد التصميم محليًا، لكنه يمنع ربط الخدمات أو تطبيق تغييرات على مشروع غير محدد.

### Phase 1 — قواعد الأعمال وهندسة قاعدة البيانات

**الحالة:** مكتملة محليًا وفق قرارات المستخدم؛ تنتظر اختيار مشروع Supabase Development قبل التطبيق السحابي.

**المهام**

- `DB-001` اعتماد قاموس البيانات والمفاهيم والحالات والتحولات.
- `DB-002` تصميم ERD وتطبيع الجداول والعلاقات.
- `DB-003` تحديد المفاتيح والقيود والفهارس وحقول التدقيق والحذف/الأرشفة.
- `DB-004` تحديد event IDs وقيود idempotency لتكاملات الويبهوك.
- `DB-005` إنشاء migrations مرتبة وقابلة للمراجعة ومثبتة بالإصدارات، مع seed اصطناعي قابل لإعادة التشغيل.
- `DB-006` إنشاء seed اصطناعي متسق مع المخطط والقواعد المعتمدة، مع مستخدم demo واحد بدور Owner.

**كيانات Phase 1 المعتمدة:** `store_settings`, `employees`, `customers`, `customer_contacts`, `customer_addresses`, `conversations`, `customer_requests`, `products`, `orders`, `order_items`, `stock_movements`, `stock_reservations`, `delivery_agents`, `delivery_attempts`, `tasks`, `activities`, `order_events`, `audit_events`, `integration_events`. لا توجد كيانات Leads أو الموردين أو الفروع في النطاق المعتمد لهذه النسخة.

**المخرجات:** `docs/BRD.md`، `docs/BUSINESS_PROCESS_WORKFLOWS.md`، `docs/ERD.md`، `docs/DATABASE_SCHEMA.md`، `docs/DEMO_DATA_PLAN.md`، `supabase/migrations/`، `supabase/seed/`، `docs/PHASE1_UPLOAD_GUIDE.md`.

**معيار الخروج المحلي:** اعتمد المستخدم قواعد الأعمال؛ وثائق العلاقات والقيود والفهارس والتدقيق والأحداث وملفات migration وseed جاهزة. تمت مراجعة الاتساق قراءةً ثابتة، ولم يُشغّل PostgreSQL محليًا.  
**بوابة التطبيق السحابي:** تحديد مشروع Development وفحص مخططه/تاريخه أو تأكيد أنه فارغ قبل النشر. لا تُطبق الملفات على مشروع غير معروف أو إنتاج.

### Phase 2 — Authentication, Security, and Access Control

**Approved scope**

- Supabase Auth linked to active employee profiles; no public sign-up for the internal CRM.
- Complete Owner/Manager/Agent/Support read matrix. The Owner writes V1 operational/admin data; no general write policies for other roles.
- Two narrow Agent RPCs allow only assigned-task/request status transitions with an `updated_at` concurrency check. The Owner alone may set sales attribution before confirmation.
- Commission and target ledger with monthly progressive tiers, `Africa/Cairo`, immutable approved periods, full Owner reversals, export audit, and security-invoker views.
- Explicit source provenance for Chatwoot/system integration records; never attribute automated events to the Owner.

**Local artifacts prepared:** `PROJECT_DECISIONS.md`, `docs/PHASE2_3_SECURITY_COMMISSION_DESIGN.md`, `docs/APPSMITH_AUTH_SPIKE.md`, `docs/PHASE2_DEPLOYMENT_AND_TEST_GUIDE.md`, `supabase/migrations/20261127000200_phase2_security_commission.sql`, `supabase/migrations/20261127000300_agent_status_rpcs.sql`, `supabase/tests/`, and manual GitHub Actions workflows.

**Status:** Files are not uploaded and migrations are not applied. The user asked not to run database tests yet. Auth linkage, RLS behavior, and the Appsmith auth spike remain unverified in Development. Do not call Phase 2 runtime-complete until the user applies the migrations and provides the result.

**Exit gate:** Confirm migration history and schema on the Development project; link the synthetic Owner Auth UID; later run role-scoped allow/deny checks and the Appsmith auth spike. No production target or service-role key in Appsmith.

### Phase 3 — Appsmith Employee Portal

**Local preparation started; live build remains gated.** The user asked to enter Phase 3 while postponing PostgreSQL tests until after upload. The nine-page build/query guide is prepared locally in `docs/PHASE3_APPSMITH_BUILD_GUIDE.md`; no Appsmith Cloud application was created or changed. Build and connect the live pages after Phase 2 is applied to Development and the Auth spike succeeds.

**Approved nine-page map:** My Dashboard; My Tasks; Customers; Requests (Leads filter); Products & Inventory; Orders & Delivery; Notifications; Reports; Targets & Commission. The portal is private in Appsmith Cloud, uses Arabic/RTL and English/LTR, and calls Supabase APIs with the signed-in user's JWT.

**Build sequence:** pass a Development Auth canary and a free-workspace RTL canary; define navigation and shared layout; implement the login/session helper; bind pages to role-scoped REST views/RPCs; check empty/error/loading states; then test direct API denials per role. Do not rely on hidden buttons for security. The RTL canary is required because the Appsmith Input RTL property is license-feature-gated in current source; the user's workspace entitlement has not been verified.

**Exit gate:** Owner workflow operates end-to-end for the demo; non-Owner reads/writes match database policies; Appsmith export and the selected plan's Git workflow are documented. Do not add paid features or send real customer messages in demo.

### Phase 4 — أتمتة n8n

**المهام**

- `AUTO-000` تأكيد توفر n8n Cloud trial وموعد انتهائها؛ الحد المنشور 14 يومًا و1,000 تنفيذ، ولا توجد خطة Cloud مجانية مستمرة. اعتماد تصدير workflows قبل الانتهاء ومصير التشغيل بعد ذلك.
- `AUTO-001` `NEXUS_INBOUND_GATEWAY`: استقبال الحدث والتحقق من مصدره ومدخلاته.
- `AUTO-002` `NEXUS_CUSTOMER_PROCESSOR`: مطابقة العميل وإنشاء/تحديث Customer Request وفق قاعدة معتمدة.
- `AUTO-003` `NEXUS_OUTBOUND_ENGINE`: إرسال التنبيهات والرسائل بعد اعتماد شروط الإرسال.
- `AUTO-004` `NEXUS_ERROR_RECOVERY`: retries آمنة، مسار فشل، وتسوية الأحداث العالقة.
- `AUTO-005` `NEXUS_MONITOR`: مقاييس وسجلات وتنبيهات تشغيلية.

**معايير مشتركة:** تحقق مدخلات، توقيع/مصادقة webhook، idempotency، structured logs، حماية الأسرار، وحدود retries. لا تُرسل رسالة عميل قبل إثبات منع التكرار والفشل الآمن.

**المخرجات:** ملفات تصدير workflows منزوعة الأسرار، عقود API، سجل أخطاء وإرشادات استعادة.

### Phase 5 — ربط Chatwoot

**المهام**

- `CHAT-001` توثيق Facebook وTelegram الموجودين بالفعل حسب تأكيد المستخدم؛ التحقق من Inbox IDs وwebhooks وخطة الحساب واستمرار الإتاحة قبل ربط NEXUS.
- `CHAT-002` توثيق معرّف العميل والمحادثة ومخطط المزامنة بين Chatwoot وNEXUS.
- `CHAT-003` استقبال الأحداث ومزامنتها مع منع التكرار ومعالجة إعادة الترتيب.
- `CHAT-004` اختبار صلاحيات Community edition للوكلاء؛ تحديد أثر غياب Roles & Permissions في النسخة المجانية.
- `CHAT-005` إعداد قوائم فشل وتسوية يدوية وسجل ارتباط الرسالة بالعميل.

**معيار الخروج:** المحادثة التجريبية ترتبط بسجل demo الصحيح، ولا تُرسل رسالة فعلية؛ يُحسم دعم القنوات قبل إضافة تكامل Facebook أو Telegram.

### Phase 6 — التقارير ومؤشرات الأداء

**المهام:** `BI-001` اعتماد تعريفات مؤشرات المبيعات والدعم، `BI-002` بناء استعلامات/Views موثوقة، `BI-003` لوحات لكل دور، `BI-004` مطابقة الأرقام مع عينة سجلات يدوية.

**المخرجات:** `REPORTING_DEFINITIONS.md` ولوحات KPI. لا يُعرض رقم قبل تعريف مصدره وطريقة حسابه.

### Phase 7 — ضمان الجودة والتحقق

**المهام:** `QA-001` مراجعة migrations، `QA-002` تحقق RLS لدور Owner والأدوار المستقبلية عند تفعيلها، `QA-003` تحقق تكامل Appsmith/API/Supabase، `QA-004` تجارب retries وidempotency والأحداث المكررة، `QA-005` تحقق Chatwoot والقنوات المعتمدة، `QA-006` تجربة النسخ الاحتياطي والاستعادة، `QA-007` مراجعة قبول المستخدم.

**معيار الخروج:** لكل متطلب حرج دليل نتيجة، ولا توجد ثغرة وصول حرجة أو رسالة مكررة غير معالجة. لا تُستخدم بيانات إنتاج خلال الاختبارات.

### Phase 8 — النشر والتشغيل

**المهام**

- `OPS-001` إنشاء مستودع GitHub خاص وهيكل الملفات بعد اعتماد Phase 0.
- `OPS-002` تعريف بيئتي تطوير وإنتاج وملفات إعداد بلا أسرار.
- `OPS-003` نشر migrations ثم API/الواجهات والـ workflows بترتيب موثق.
- `OPS-004` إعداد DNS/TLS/الأسرار/النسخ الاحتياطية والمراقبة حسب المنصة المختارة.
- `OPS-005` كتابة خطة rollback واستعادة الخدمة وتصدير موارد Appsmith وn8n.
- `OPS-006` تسليم runbook للتشغيل والصيانة وتكلفة شهرية فعلية بعد اختبار الاستخدام.

**معيار الخروج:** نشر سحابي موثق، استعادة نسخة احتياطية جُرّبت، مؤشرات الصحة معروفة، ومواعيد انتهاء التجارب والتكاليف المستقبلية مكتوبة. لا يُفترض أن خطة تجريبية تصلح لتشغيل دائم.

## طريقة تقسيم العمل ومراجعة كل مهمة

تُسجل كل مهمة كعنصر مستقل بهذه الحقول:

- المعرّف والهدف والنطاق ومعايير القبول.
- الملفات التي ستتغير وأثر التغيير على قاعدة البيانات.
- الاعتماديات والمخاطر والأسئلة التي تحتاج قرارًا.
- التحقق المطلوب، نتيجة التحقق، والدليل أو الرابط.
- القيود المعروفة والمهمة التالية.

التدفق: **فهم المتطلب → تحديد الأسئلة المفتوحة → تصميم صغير → تنفيذ المهمة → مراجعة الصلاحيات والآثار → تحقق حسب معايير المهمة → تحديث `PROJECT_STATUS.md`**. تُعزل التغييرات بفرع عند تهيئة Git، ويُدمج كل نطاق بعد مراجعته. لا تنتقل المرحلة تلقائيًا لمجرد انتهاء كتابة الكود.

## الهيكل المقترح للمستودع بعد التدقيق

```text
docs/                  قرارات الأعمال والمعمارية والأمان والتشغيل
supabase/migrations/   تغييرات قاعدة البيانات المراجعة
supabase/seed/         بيانات تطوير اصطناعية فقط
n8n/                   exports منزوعة الأسرار ووثائق workflows
appsmith/              exports أو توثيق الموارد بحسب دعم الإصدار والخطة
tests/                 تحقق آلي للتكاملات والسياسات عندما يعتمد نطاق التنفيذ
README.md
PROJECT_STATUS.md
AGENTS.md
.env.example           أسماء الإعدادات وقيم إرشادية فقط
```

