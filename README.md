# NEXUS CRM

**CRM & Business Operations Automation Platform**

NEXUS هو نظام داخلي لإدارة العملاء والمبيعات والطلبات والمهام والمحادثات، مع بوابة للموظفين وأتمتة للأحداث.

## التقنية المقترحة

- **Database & Auth:** Supabase / PostgreSQL
- **Employee Portal:** Appsmith
- **Automation:** n8n Cloud للتقييم التجريبي؛ خيار التشغيل المجاني المستمر غير محسوم
- **Customer communication:** المستخدم يؤكد أن Facebook وTelegram متصلان بالفعل في Chatwoot؛ يجب التحقق من أهلية الخطة الحالية قبل الاعتماد على استمرارهما بعد التجربة
- **Source control:** مستودع GitHub خاص
- **AI services:** خارج نطاق V1

التصميم المقترح تطبيق CRM معياري واحد، مع workflows مستقلة في n8n. النسخة الأولى لمستخدم واحد، بقواعد عمل ومخطط قاعدة بيانات وبيانات demo اصطناعية جاهزة محليًا. يلي ذلك اختيار مشروع Supabase Development وفحصه، ثم رفع الملفات وتطبيق المخطط، وبعده الصلاحيات والواجهات والتكاملات. أسلوب العمل الحالي سحابي عبر المتصفح دون تثبيت خدمات على الجهاز.

## الحالة الحالية

المجلد يحتوي على وثائق التخطيط والتدقيق، ملفات Phase 1 لـ Supabase (migrations وبيانات demo)، وحزمة UX/UI المرجعية (tokens ومكونات وأمثلة وأدوات تحقق). الحزمة المرجعية ليست تطبيق NEXUS ولا n8n workflows. لا يوجد كود CRM أو مستودع Git محلي؛ لم تُرفع ملفات Phase 1 إلى GitHub ولم تُطبق على مشروع Supabase. مخرجات Phase 1 المحلية مكتملة؛ تدقيق اللوحات السحابية في Phase 0 ما زال مفتوحًا جزئيًا.

ابدأ من [حالة المشروع](PROJECT_STATUS.md)، ثم راجع [خطة التنفيذ](docs/IMPLEMENTATION_ROADMAP.md)، [دليل رفع Phase 1](docs/PHASE1_UPLOAD_GUIDE.md)، [خطة بيانات demo](docs/DEMO_DATA_PLAN.md)، و[تقييم الخطط المجانية](docs/PLATFORM_COSTS.md).

# NEXUS-Automation-
# NEXUS-Automation-
