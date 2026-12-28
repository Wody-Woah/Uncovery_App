-- 0008: a profile's private fields (clean date, intent, spending, timezone, reminders) are readable
-- only by its owner. Other people's name, photo and bio come from public_profiles (0007).
--
-- RUN ONLY AFTER the website and the iPhone app read other people from public_profiles
-- (otherwise names and photos of other members disappear on the old builds).

drop policy if exists "Authenticated users can view all profiles" on public.profiles;
-- "profiles_select_own" (id = auth.uid()) stays.
