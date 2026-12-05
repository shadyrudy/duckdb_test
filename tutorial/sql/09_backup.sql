-- Run in the dedicated lab database. Use a NEW destination for each real backup.
EXPORT DATABASE 'tutorial/output/backup' (FORMAT PARQUET);
