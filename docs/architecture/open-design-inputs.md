# Open Design Inputs

The following design materials are pending and must be supplied before implementing the affected behavior. This list deliberately does not fill gaps with guessed fields, endpoints, or rules.

## Required design documents

1. **PostgreSQL migration/versioning expectations:** the reviewed schema, tables, columns, types, constraints, indexes, and relations are documented in `docs/database/`; migration strategy and versioning expectations remain to be specified before migrations are generated.
2. **API contracts:** all `/api/v1` contracts, including request/response formats, validation, error behavior, and the contract between Spring Boot and FastAPI.
3. **Detailed component designs:** module responsibilities, workflows, UI states, service boundaries, and component-specific implementation expectations.

## Additional decisions needed where not covered by those documents

- Authentication/session or token approach, password/account recovery behavior, email verification lifecycle, and authorization policy.
- Async job lifecycle, states, retry/idempotency rules, and how clients learn job progress/completion.
- Audio upload limits, temporary/permanent storage location, file validation, and cleanup timing. The approved success-deletion and failure-retention rules remain fixed.
- Supported browsers and behavior when Web Speech API is unavailable or differs by browser.
- Ollama model(s), hardware expectations, AI request boundaries, and retention of generated outputs.
- Exact hybrid question-answering strategy and its source/citation behavior, if applicable.
- Quiz input/output requirements beyond the approved user-customizable quiz size.
- Chrome extension capabilities, permissions, authentication flow, and communication with the application.
- Development and deployment targets, local service provisioning, and production topology.
- Runtime version pins and dependency compatibility matrix, especially Python/faster-whisper/CTranslate2 and Java/Spring Boot.

## Change control

Approved architecture decisions in `overview.md` are fixed. Pending details should be filled from the supplied System Design materials or explicitly reviewed and approved before implementation. Do not introduce database fields, endpoints, business rules, or alternative infrastructure to bridge an undocumented gap.
