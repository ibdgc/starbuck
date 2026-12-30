# Ingestion Design – From CSV Exports to the New Database

## 1. Overview
The CSV files exported from the legacy LIMS are treated as **source data**.  We load them into **staging tables**, then transform the rows into the normalized schema defined in `logical_schema.sql`.  All operations are performed in Python (pandas) with a PostgreSQL backend using `psycopg2` (or SQLAlchemy if preferred).

## 2. Staging Tables (temporary, per‑import run)
```sql
CREATE TEMP TABLE stg_raw (
    file_name   TEXT,
    raw_json    JSONB   -- each CSV row rendered as a JSON object for flexible parsing
);
```
*Each CSV is read with `pandas.read_csv(..., dtype=str)` to preserve raw strings, then `to_dict(orient="records")` converts rows to JSON which are inserted into `stg_raw`.*

## 3. Transformation Steps (pseudo‑code)
```python
import pandas as pd, psycopg2, json
from datetime import datetime

conn = psycopg2.connect(...)
cur = conn.cursor()

# 1️⃣ Load each CSV into staging (one table per source file)
for csv_path in csv_paths:
    df = pd.read_csv(csv_path, dtype=str).fillna('')
    records = df.to_dict(orient='records')
    cur.execute("INSERT INTO stg_raw (file_name, raw_json) VALUES (%s, %s)",
                [(csv_path.name, json.dumps(r)) for r in records])

# 2️⃣ Build Subject records
cur.execute("SELECT DISTINCT raw_json->>'CD Ileal Subjects' FROM stg_raw WHERE raw_json->>'CD Ileal Subjects' <> ''")
subjects = cur.fetchall()
for (subject_code,) in subjects:
    cur.execute(
        "INSERT INTO subject (subject_code) VALUES (%s) ON CONFLICT (subject_code) DO NOTHING",
        (subject_code,)
    )

# 3️⃣ Build Specimen records – one per unique combination of subject+date+site+location+event
cur.execute("""
    SELECT DISTINCT
        raw_json->>'CD Ileal Subjects' AS subject_code,
        raw_json->>'Date' AS collection_date,
        raw_json->>'Site' AS site,
        raw_json->>'Location' AS location,
        raw_json->>'Folder' AS folder,
        raw_json->>'Redcap Event Name' AS redcap_event,
        raw_json->>'Replicate' AS replicate,
        raw_json->>'Sample ID' AS legacy_specimen_id
    FROM stg_raw
    WHERE raw_json->>'Is Aliquot' = 'False' OR raw_json->>'Is Aliquot' = ''
""")
for row in cur.fetchall():
    cur.execute(
        """INSERT INTO specimen (subject_id, collection_date, site, location, folder, redcap_event, replicate, legacy_specimen_id)
           SELECT s.subject_id, %s::timestamptz, %s, %s, %s, %s, %s::int, %s
           FROM subject s WHERE s.subject_code = %s""",
        (row[1], row[2], row[3], row[4], row[5], row[6] or None, row[7], row[0])
    )

# 4️⃣ Build Aliquot records (rows where Is Aliquot = True)
cur.execute("SELECT raw_json FROM stg_raw WHERE raw_json->>'Is Aliquot' = 'True'")
for (blob,) in cur.fetchall():
    data = json.loads(blob)
    # resolve specimen FK via subject+date+site+location
    cur.execute(
        """SELECT specimen_id FROM specimen s
           JOIN subject sub ON s.subject_id = sub.subject_id
           WHERE sub.subject_code = %s AND s.collection_date = %s::timestamptz
           AND s.site = %s AND s.location = %s""",
        (data['CD Ileal Subjects'], data['Date'], data['Site'], data['Location'])
    )
    specimen_id = cur.fetchone()[0]
    cur.execute(
        """INSERT INTO aliquot (specimen_id, amount, units, freeze_thaw_count,
                                      storage_unit, storage_row, storage_col, storage_location,
                                      is_aliquot, aliquot_total_amount, aliquot_created_count,
                                      legacy_aliquot_id)
           VALUES (%s, %s::numeric, %s, %s::int,
                   %s, %s, %s, %s,
                   TRUE, %s::numeric, %s::int, %s)""",
        (specimen_id, data.get('Amount'), data.get('Units'), data.get('Freeze/Thaw Count'),
         data.get('Storage Unit'), data.get('Storage Row'), data.get('Storage Col'),
         data.get('Storage Location'), data.get('Aliquot Total Amount'), data.get('Aliquots Created Count'),
         data.get('Sample ID'))
    )

# 5️⃣ Create Sample rows – they link to either a specimen or an aliquot
#   (Later, after projects/platforms are inserted, we will UPDATE the foreign keys.)
cur.execute("SELECT raw_json FROM stg_raw")
for (blob,) in cur.fetchall():
    d = json.loads(blob)
    # Resolve parent – if aliquot info exists use aliquot_id, else specimen_id
    parent_id = None
    parent_table = None
    if d.get('Is Aliquot') == 'True':
        cur.execute("SELECT aliquot_id FROM aliquot WHERE legacy_aliquot_id = %s", (d['Sample ID'],))
        parent_id = cur.fetchone()[0]
        parent_table = 'aliquot_id'
    else:
        cur.execute("SELECT specimen_id FROM specimen WHERE legacy_specimen_id = %s", (d['Sample ID'],))
        parent_id = cur.fetchone()[0]
        parent_table = 'specimen_id'
    cur.execute(
        f"""INSERT INTO sample ({parent_table}, status, created_at, created_by,
                               checked_out, checked_out_by, legacy_sample_id)
            VALUES (%s, %s, %s::timestamptz, %s, %s::boolean, %s, %s)""",
        (parent_id, d.get('Status'), d.get('Created'), d.get('Created By'),
         d.get('Checked Out') == 'True', d.get('Checked Out By'), d.get('Sample ID'))
    )

# 6️⃣ Load Job listings (if present)
cur.execute("SELECT raw_json FROM stg_raw WHERE file_name LIKE 'JobsListing%'")
for (blob,) in cur.fetchall():
    j = json.loads(blob)
    # Resolve sample_id (or aliquot_id) via legacy ID
    cur.execute("SELECT sample_id FROM sample WHERE legacy_sample_id = %s", (j['Sample ID'],))
    sample_id = cur.fetchone()[0]
    cur.execute(
        """INSERT INTO job (sample_id, pipeline_name, status, start_time, end_time,
                             parameters, result_uri, log_uri)
            VALUES (%s, %s, %s, %s::timestamptz, %s::timestamptz,
                    %s::jsonb, %s, %s)""",
        (sample_id, j.get('Pipeline'), j.get('Status'), j.get('Start Time'), j.get('End Time'),
         json.dumps(j.get('Parameters') or {}), j.get('Result Path'), j.get('Log Path'))
    )

conn.commit()
```

### Key Points
* **Staging** isolates raw parsing errors – you can inspect `stg_raw` before committing.
* **Audit trail**: after each `INSERT/UPDATE/DELETE` we fire a trigger (`audit_trigger`) that records the change into `audit_log`.  A generic trigger function can be attached to any table:
```sql
CREATE OR REPLACE FUNCTION audit_trigger_func() RETURNS trigger AS $$
BEGIN
    INSERT INTO audit_log(entity_type, entity_id, action, performed_by, details)
    VALUES (TG_TABLE_NAME, COALESCE(NEW.id, OLD.id), TG_OP, current_user,
            row_to_json(NEW)::jsonb);
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

-- Example attachment
CREATE TRIGGER trg_audit_subject AFTER INSERT OR UPDATE OR DELETE ON subject
FOR EACH ROW EXECUTE FUNCTION audit_trigger_func();
```
* **Transactional safety** – the whole import for a given CSV batch runs inside a single `BEGIN … COMMIT`; any error rolls back.
* **Extensibility** – once the mapping files for `project` and `platform` are available, a similar lookup step can populate those tables and update the `sample.project_id` / `sample.platform_id` columns.

## 4. Running the Ingestion
```bash
# Activate the idhub‑dev environment (conda activate idhub-dev)
python ingest.py \
    --csv-dir ./source_data \
    --db-url postgresql://user:pass@localhost/starbuck
```
The script will:
1. Scan the directory for `*.csv` files.
2. Create the temporary staging table.
3. Perform the transformation pipeline described above.
4. Output a short report (rows inserted per table, any rows skipped due to validation). 

## 5. Validation Checklist
* All **subject codes** are unique and referenced by specimens.
* Every **specimen** has a non‑null `subject_id`.
* Every **aliquot** references a valid specimen.
* Every **sample** references either an aliquot or a specimen and points to a `project`/`platform` (these will be NULL until mapping files are loaded). 
* `audit_log` contains at least one entry per table for the import run.

---
This design gives you a clean, searchable relational model while preserving the original CSV identifiers for traceability.  When you have the project‑platform mapping files, we can extend the pipeline to populate those dimensions and then re‑export the data into the new normalized tables.
