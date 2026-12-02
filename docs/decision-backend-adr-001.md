# PEGACLUB — Decisión técnica de backend (ADR-001)

**Estado:** recomendación técnica para aprobación; no hay proveedor contratado ni proyecto creado.
**Fecha:** 2026-12-02
**Mercado inicial:** Chile.

## Decisión recomendada

Adoptar **Supabase (PostgreSQL + Auth + Storage + Row Level Security)** como backend del MVP, sujeto a validar región, límites del plan y configuración de seguridad antes de incorporar datos reales.

No elegir Firebase para este MVP. Firebase es válido y ofrece cuotas gratuitas útiles, pero su modelo documental no encaja tan directamente con las relaciones centrales de Pegaclub: personas, organizaciones, miembros, vacantes, postulaciones, consentimientos y auditoría. PostgreSQL permite restricciones únicas, claves foráneas, transacciones y consultas relacionales.

## Comparación resumida

| Criterio | Supabase | Firebase |
|---|---|---|
| Modelo de datos | PostgreSQL relacional | Firestore documental / Realtime Database |
| Relaciones y consistencia | SQL, FK, UNIQUE y transacciones | Requiere modelado/desnormalización y reglas propias |
| Identidad | Supabase Auth integrado | Firebase Authentication |
| Archivos | Supabase Storage con políticas | Cloud Storage for Firebase |
| Autorización | PostgreSQL RLS + grants | Security Rules y controles backend |
| Portabilidad | Alta en datos: PostgreSQL estándar; Auth/Storage requieren migración | Mayor dependencia del ecosistema y modelo Firebase |
| MVP gratuito | DB 500 MB, Auth hasta 50.000 MAU, Storage 1 GB; proyecto puede pausarse tras 1 semana inactivo | Cuotas gratuitas por producto; límites por lecturas/escrituras/almacenamiento |
| Producción | Pro desde USD 25/mes; revisar cómputo y uso | Blaze por consumo al superar cuotas o usar servicios de pago |

Los límites y precios cambian; se deben recalcular antes de abrir el servicio al público. No interpretar el plan gratuito como garantía de operación productiva.

## Región y residencia de datos

Para usuarios iniciales en Chile, evaluar **South America (São Paulo), AWS sa-east-1** como primera opción por proximidad geográfica. Supabase indica que la región determina dónde se almacenan los datos primarios y que la región elegida no se puede cambiar después; migrar exige crear otro proyecto y migrar datos. La selección debe confirmarse antes de crear el proyecto.

La región de São Paulo no equivale a cumplimiento legal chileno ni resuelve por sí sola transferencias internacionales, contratos, retención o derechos de titulares. Antes de tratar datos personales reales se requiere revisión legal y contractual.

## Arquitectura objetivo

- Frontend web: sitio actual, evolucionado a aplicación modular.
- Backend de datos: PostgreSQL gestionado por Supabase.
- Identidad: Supabase Auth; verificación de correo; recuperación segura.
- Autorización: RLS obligatoria en todas las tablas expuestas; grants mínimos.
- Documentos: Storage privado para CV; URLs firmadas de corta duración; validación de MIME, tamaño y análisis de archivos.
- Operaciones privilegiadas: funciones de servidor / Edge Functions; secretos nunca en frontend.
- Auditoría: eventos mínimos para cambios de permisos, vacantes y postulaciones.
- Entornos: desarrollo y producción separados; migraciones SQL versionadas en Git.
- Pruebas: supabase test db con casos positivos y negativos para cada política RLS.

## Modelo de seguridad obligatorio

1. Perfil de candidato privado por defecto; solo el titular lo modifica.
2. Empresa solo consulta vacantes y postulaciones de organizaciones donde tiene membresía activa y rol suficiente.
3. Empresa no verificada no publica ofertas.
4. Visitantes solo leen vacantes publicadas y campos explícitamente públicos.
5. CV nunca usa URL pública permanente.
6. service_role / secret key solo en servidor, nunca en navegador ni repositorio.
7. Toda tabla en esquema expuesto tiene RLS, grants explícitos y pruebas de SELECT/INSERT/UPDATE/DELETE.
8. La autorización no depende de user_metadata editable por el usuario.
9. Pruebas de aislamiento entre dos candidatos y dos empresas antes de producción.
10. Datos de prueba sintéticos hasta completar revisión legal y controles.

## Fases de implementación

### 0 — Aprobación y preparación
- Confirmar titularidad de cuenta y región São Paulo.
- Crear proyecto únicamente con autorización del titular; no contratar plan ni agregar método de pago sin autorización.
- Configurar secretos en entorno seguro.
- Mantener el sitio actual funcionando mientras se construye el backend.

### 1 — Fundación
- Migraciones iniciales: profiles, organizations, organization_members, jobs, applications, consent_records, audit_events.
- Auth, roles y RLS.
- Pruebas de aislamiento multiusuario y multiempresa.
- No cargar datos reales.

### 2 — Producto funcional
- Perfil, carga privada de CV, vacantes, postulación, seguimiento y retiro.
- Moderación/verificación de empresas.
- Panel administrativo mínimo.

### 3 — Validación
- Pruebas E2E, accesibilidad, límites, abuso y eliminación de datos.
- Revisión legal de privacidad, términos y retención.
- Piloto cerrado con datos de prueba; luego piloto real solo con controles y consentimiento.

## Riesgos y mitigaciones

- **Pausa en Free:** Supabase Free puede pausar proyectos inactivos. Mitigación: usarlo solo para desarrollo/piloto y presupuestar Pro antes de operación continua.
- **Región irreversible:** confirmar São Paulo antes de crear el proyecto.
- **RLS mal configurada:** pruebas SQL por tabla y pruebas negativas entre usuarios/empresas; no basta con que el frontend oculte botones.
- **CV y datos personales:** almacenamiento privado, acceso temporal, minimización y borrado verificable.
- **Costos variables:** alertas, límites y revisión mensual; no desactivar controles de gasto.
- **Cumplimiento:** la elección de proveedor/región no es asesoría ni certificación legal.

## Condiciones de salida para producción

- Todas las tablas expuestas tienen RLS y grants mínimos.
- Suite de seguridad pasa en CI.
- Ningún secreto aparece en frontend o Git.
- Dos empresas QA no pueden acceder entre sí.
- Dos candidatos QA no pueden acceder entre sí.
- CV privado no se descarga sin autorización.
- Consentimiento, eliminación y auditoría están probados.
- Política de privacidad y términos revisados.
- Presupuesto operativo y responsable de incidentes definidos.

## Fuentes oficiales consultadas

- Supabase pricing: https://supabase.com/pricing
- Supabase regions: https://supabase.com/docs/guides/platform/regions
- Supabase Row Level Security: https://supabase.com/docs/guides/database/postgres/row-level-security
- Firebase pricing: https://firebase.google.com/pricing
- Firebase pricing plans: https://firebase.google.com/docs/projects/billing/firebase-pricing-plans

**Conclusión:** Supabase es la opción técnica más coherente para el modelo relacional y multiempresa de Pegaclub. Esta decisión es una recomendación documentada, no una integración activa. El siguiente paso técnico es preparar migraciones SQL y pruebas RLS en el repositorio, sin conectar todavía credenciales ni datos reales.


## Contrato de publicación pública

La tabla `jobs` no concede SELECT directo al rol anónimo. Las ofertas públicas se consultan mediante `public.list_public_jobs()`, una función de lectura con columnas limitadas, que solo devuelve ofertas publicadas, vigentes y pertenecientes a organizaciones verificadas. El frontend público debe consumir ese RPC y no consultar tablas base directamente. El rol anónimo no recibe acceso a postulaciones, perfiles, membresías ni datos de empresas no públicos.

Los cambios de estado de vacantes y postulaciones quedan reservados a operaciones de servidor. El cliente solo puede crear borradores con los campos permitidos y presentar una postulación; no puede establecer el estado de una vacante ni falsificar la fecha de consentimiento.
