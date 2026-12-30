# Entity‑Relationship Diagram

```mermaid
erDiagram
    SUBJECT ||--o{ SPECIMEN : "has"
    SPECIMEN ||--o{ ALIQUOT : "generates"
    SPECIMEN ||--o{ SAMPLE : "can be used as"
    ALIQUOT ||--o{ SAMPLE : "can be used as"
    SAMPLE }|..|{ PROJECT : "belongs to"
    SAMPLE }|..|{ PLATFORM : "generated on"
    SAMPLE ||--o{ JOB : "processed by"
    JOB ||--o{ FILE_REFERENCE : "produces"
    SUBJECT }|..|{ AUDIT_LOG : "changes logged"
    SPECIMEN }|..|{ AUDIT_LOG : "changes logged"
    ALIQUOT }|..|{ AUDIT_LOG : "changes logged"
    SAMPLE }|..|{ AUDIT_LOG : "changes logged"
    JOB }|..|{ AUDIT_LOG : "changes logged"
```

The diagram captures:
* One‑to‑many relationships (subject→specimen, specimen→aliquot, etc.)
* Many‑to‑many‑like joins via the **Sample** wrapper (a sample may reference either a specimen or an aliquot)
* Business dimensions (**Project**, **Platform**)
* Auditing of all core entities.
