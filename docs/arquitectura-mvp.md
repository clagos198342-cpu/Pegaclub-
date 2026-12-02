# PEGACLUB — Arquitectura funcional del MVP

**Estado:** especificación técnica inicial; no es una implementación desplegada.  
**Mercado inicial:** Chile.  
**Producto:** plataforma de empleabilidad inteligente, complementaria a los servicios B2B de Vínculo Consultores.

## 1. Objetivo del MVP

Convertir el prototipo estático en una plataforma multiusuario donde una persona pueda crear un perfil laboral, descubrir vacantes verificadas y registrar postulaciones; y donde una empresa autorizada pueda publicar y administrar vacantes.

La IA se incorpora como apoyo de empleabilidad después de resolver identidad, permisos, persistencia y privacidad. No debe tomar decisiones de contratación ni descartar candidatos automáticamente.

## 2. Roles y permisos

| Rol | Capacidades principales |
|---|---|
| Visitante | Ver contenido público y vacantes publicadas |
| Persona | Administrar su perfil, CV, postulaciones y preferencias |
| Empresa | Administrar su organización y sus vacantes |
| Reclutador | Gestionar vacantes y postulaciones autorizadas de su empresa |
| Moderador | Revisar reportes, ocultar contenido y registrar motivos |
| Administrador | Gestionar usuarios, organizaciones, permisos y auditoría |

Reglas:
- Una persona solo puede editar su propio perfil y sus postulaciones.
- Un miembro de empresa solo accede a los datos de su organización y según su rol.
- La información de contacto no se expone públicamente por defecto.
- Las acciones privilegiadas deben quedar registradas en auditoría.
- El acceso de soporte no habilita lectura indiscriminada de CV ni datos sensibles.

## 3. Modelo de datos inicial

### users
- id (UUID, PK)
- email_normalized (único)
- display_name
- status (pending, active, suspended, deleted)
- created_at, updated_at

### candidate_profiles
- id (UUID, PK)
- user_id (FK users, único)
- headline
- summary
- region, commune
- visibility (private, recruiters, public)
- consent_version, consent_at
- created_at, updated_at

### candidate_documents
- id (UUID, PK)
- user_id (FK users)
- storage_key (privado; nunca URL pública permanente)
- file_name, mime_type, size_bytes
- scan_status
- created_at, deleted_at

### organizations
- id (UUID, PK)
- legal_name
- display_name
- rut (dato restringido y cifrado/mascarado donde corresponda)
- verification_status (unverified, pending, verified, rejected)
- created_at, updated_at

### organization_members
- organization_id (FK organizations)
- user_id (FK users)
- role (owner, recruiter, viewer)
- status
- UNIQUE(organization_id, user_id)

### jobs
- id (UUID, PK)
- organization_id (FK organizations)
- created_by (FK users)
- title, description
- region, commune, work_mode
- employment_type
- salary_min, salary_max, salary_currency
- status (draft, pending_review, published, paused, closed, rejected)
- published_at, expires_at
- created_at, updated_at

### applications
- id (UUID, PK)
- job_id (FK jobs)
- candidate_user_id (FK users)
- status (submitted, in_review, interview, offer, hired, rejected, withdrawn)
- candidate_consent_at
- created_at, updated_at
- UNIQUE(job_id, candidate_user_id)

### moderation_reports
- id (UUID, PK)
- reporter_user_id (FK users, nullable for guest reports)
- target_type, target_id
- reason, details
- status (open, reviewing, resolved, dismissed)
- moderator_user_id, resolution_note, resolved_at

### audit_events
- id (UUID, PK)
- actor_user_id (FK users, nullable for system events)
- action, resource_type, resource_id
- metadata_minimized
- created_at

Todas las tablas de negocio deben incluir timestamps y claves foráneas. Los identificadores no sustituyen autorización: cada consulta debe validar ownership y pertenencia organizacional.

## 4. Flujos críticos

### Alta de persona
1. Registro y verificación de correo.
2. Aceptación explícita de términos y política vigentes.
3. Perfil privado por defecto.
4. Carga opcional de CV en almacenamiento privado con validación de tipo, tamaño y análisis de archivo.
5. La persona elige cuándo y con quién compartir sus datos.

### Alta de empresa y vacante
1. Registro de usuario.
2. Creación de organización en estado no verificado.
3. Verificación de la organización antes de habilitar publicación pública.
4. Vacante en borrador; validación de campos y revisión anti-fraude.
5. Publicación, expiración, pausa y cierre con trazabilidad.

### Postulación
1. La persona inicia postulación a una vacante activa.
2. Se informa qué datos verá la empresa.
3. La persona confirma el envío.
4. La empresa solo ve postulaciones recibidas para sus vacantes.
5. La persona puede revisar el estado y retirar su postulación cuando corresponda.

## 5. Seguridad y privacidad no negociables

- Autenticación segura y verificación de correo.
- Autorización del lado servidor en cada endpoint y consulta.
- Aislamiento por organización y por usuario; pruebas negativas de acceso cruzado.
- CV y documentos en almacenamiento privado, con URLs temporales y control de descarga.
- No almacenar contraseñas en texto plano; usar proveedor o mecanismo robusto de autenticación.
- Validación de entradas, límites de tamaño, rate limiting y protección contra abuso.
- Secretos solo en variables seguras del entorno; nunca en el repositorio ni frontend.
- Consentimiento versionado, minimización de datos, retención y mecanismo de eliminación.
- Registro de accesos administrativos y cambios relevantes.
- Procedimiento de reporte, moderación y bloqueo de ofertas fraudulentas.
- No pedir RUT, domicilio exacto, antecedentes sensibles ni datos no necesarios en el perfil público.

## 6. API lógica inicial

- `POST /auth/register`, `POST /auth/verify`, `POST /auth/login`
- `GET/PATCH /me/profile`
- `POST /me/documents`, `DELETE /me/documents/:id`
- `GET /jobs`, `GET /jobs/:id`
- `POST /organizations`, `POST /organizations/:id/members`
- `POST /organizations/:id/jobs`
- `PATCH /jobs/:id`, `POST /jobs/:id/publish`, `POST /jobs/:id/close`
- `POST /jobs/:id/applications`
- `GET /me/applications`
- `GET /organizations/:id/applications` (solo roles autorizados)
- `POST /reports`, `PATCH /moderation/reports/:id`

Los endpoints son contratos propuestos, no rutas existentes.

## 7. Criterios de aceptación del MVP

1. Una persona puede registrarse, verificar correo y editar su perfil.
2. El perfil y el CV no son accesibles sin autorización.
3. Una empresa no verificada no puede publicar vacantes públicas.
4. Una empresa no puede leer postulaciones de otra organización.
5. Una persona no puede leer ni modificar perfiles ajenos.
6. Una persona no puede postular dos veces a la misma vacante.
7. Una vacante cerrada o expirada no acepta postulaciones.
8. La persona puede consultar y retirar sus postulaciones.
9. Una oferta reportada puede pasar a revisión y quedar oculta con motivo.
10. Los cambios de permisos y las acciones administrativas quedan auditados.
11. Hay pruebas automatizadas para los casos autorizados y los intentos de acceso indebido.
12. La interfaz no presenta registros de demostración como vacantes reales.

## 8. Orden de implementación recomendado

**Fase 0 — Decisión técnica:** elegir backend, base de datos, autenticación, almacenamiento y hosting considerando costo, portabilidad, seguridad y capacidad operativa.

**Fase 1 — Fundación:** esquema de datos, autenticación, roles, aislamiento, auditoría y pruebas de autorización.

**Fase 2 — Producto laboral:** perfiles, CV privado, organizaciones, verificación de empresas, vacantes y postulaciones.

**Fase 3 — Confianza:** moderación, reportes, controles anti-fraude, privacidad, eliminación y panel administrativo.

**Fase 4 — IA:** asistente de CV y entrevistas con consentimiento; explicaciones y control humano; sin ranking opaco ni decisiones automáticas de selección.

## 9. Decisiones todavía abiertas

- Proveedor de backend y región de alojamiento.
- Proveedor de autenticación.
- Almacenamiento documental y análisis antivirus.
- Política legal final y plazos de retención.
- Reglas de verificación de empresas y moderación.
- Modelo de negocio y límites entre funciones gratuitas y pagadas.

No se debe conectar ni cargar información real de candidatos hasta cerrar estas decisiones, implementar los controles y superar pruebas de seguridad.
