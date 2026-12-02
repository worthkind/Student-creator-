DO $$
BEGIN
 IF current_database() <> 'campus_ci' THEN
  RAISE EXCEPTION 'Disposable campus_ci database required';
 END IF;
 IF to_regnamespace('storage') IS NOT NULL THEN
  RAISE EXCEPTION 'Existing Storage schema must not be replaced';
 END IF;
END;
$$;

CREATE SCHEMA storage;
CREATE TABLE storage.buckets (
 id text PRIMARY KEY,
 name text NOT NULL,
 public boolean NOT NULL DEFAULT false,
 file_size_limit bigint,
 allowed_mime_types text[]
);
CREATE TABLE storage.objects (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 bucket_id text NOT NULL REFERENCES storage.buckets(id),
 name text NOT NULL,
 owner_id uuid,
 UNIQUE(bucket_id,name)
);
ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA storage TO anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON storage.objects TO anon,authenticated;
GRANT SELECT ON storage.buckets TO anon,authenticated;
