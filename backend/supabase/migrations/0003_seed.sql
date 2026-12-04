-- Seed: 3 fields, subcategories, Egypt's 27 governorates (blueprint Sections 1 & 10)

insert into public.categories (slug, name_ar, name_en, accent_color)
values
  ('art', 'فن', 'Art', '#7C3AED'),
  ('sport', 'رياضة', 'Sport', '#15803D'),
  ('literature', 'أدب', 'Literature', '#B45309')
on conflict (slug) do nothing;

insert into public.subcategories (category_id, slug, name_ar, name_en)
select c.id, v.slug, v.name_ar, v.name_en
from public.categories c
join (values
  ('art', 'singing', 'غناء', 'Singing'),
  ('art', 'acting', 'تمثيل', 'Acting'),
  ('art', 'drawing', 'رسم', 'Drawing'),
  ('art', 'music', 'موسيقى', 'Music'),
  ('art', 'photography', 'تصوير', 'Photography'),
  ('art', 'design', 'تصميم', 'Design'),
  ('sport', 'football', 'كرة قدم', 'Football'),
  ('sport', 'swimming', 'سباحة', 'Swimming'),
  ('sport', 'martial-arts', 'فنون قتالية', 'Martial Arts'),
  ('sport', 'athletics', 'ألعاب قوى', 'Athletics'),
  ('literature', 'poetry', 'شعر', 'Poetry'),
  ('literature', 'writing', 'كتابة', 'Writing'),
  ('literature', 'novels', 'روايات', 'Novels'),
  ('literature', 'short-stories', 'قصص قصيرة', 'Short Stories')
) as v(cat, slug, name_ar, name_en) on v.cat = c.slug
on conflict (category_id, slug) do nothing;

insert into public.governorates (name_ar, name_en)
select v.name_ar, v.name_en from (values
  ('القاهرة', 'Cairo'),
  ('الجيزة', 'Giza'),
  ('الإسكندرية', 'Alexandria'),
  ('الدقهلية', 'Dakahlia'),
  ('البحر الأحمر', 'Red Sea'),
  ('البحيرة', 'Beheira'),
  ('الفيوم', 'Faiyum'),
  ('الغربية', 'Gharbia'),
  ('الإسماعيلية', 'Ismailia'),
  ('المنوفية', 'Monufia'),
  ('المنيا', 'Minya'),
  ('القليوبية', 'Qalyubia'),
  ('الوادي الجديد', 'New Valley'),
  ('السويس', 'Suez'),
  ('أسوان', 'Aswan'),
  ('أسيوط', 'Asyut'),
  ('بني سويف', 'Beni Suef'),
  ('بورسعيد', 'Port Said'),
  ('دمياط', 'Damietta'),
  ('الشرقية', 'Sharqia'),
  ('جنوب سيناء', 'South Sinai'),
  ('كفر الشيخ', 'Kafr El Sheikh'),
  ('مطروح', 'Matrouh'),
  ('الأقصر', 'Luxor'),
  ('قنا', 'Qena'),
  ('شمال سيناء', 'North Sinai'),
  ('سوهاج', 'Sohag')
) as v(name_ar, name_en)
where not exists (select 1 from public.governorates g where g.name_en = v.name_en);
