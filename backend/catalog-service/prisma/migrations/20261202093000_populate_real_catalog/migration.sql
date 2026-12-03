-- ApuntesUCT | carga inicial de catálogo académico documentado
-- Fuentes consultadas el 02-12-2026. No incluye profesores ni materiales.
-- LOCAL-* son identificadores internos, NO códigos académicos oficiales.
-- Los códigos de universidad y carrera son claves internas; UCT/ICI se conserva.
-- No mezclar planes de estudio. Ver notas de cada bloque.
-- No modifica registros previos (incluidos datos demo). Revisar antes de producción.
BEGIN;

INSERT INTO "universities" ("id", "code", "name", "active", "created_at", "updated_at") VALUES
(gen_random_uuid()::text, 'UCT', 'Universidad Católica de Temuco', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
(gen_random_uuid()::text, 'UFRO', 'Universidad de La Frontera', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
(gen_random_uuid()::text, 'UDEC', 'Universidad de Concepción', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
(gen_random_uuid()::text, 'UACH', 'Universidad Austral de Chile', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
(gen_random_uuid()::text, 'UCH', 'Universidad de Chile', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
ON CONFLICT ("code") DO NOTHING;

-- UCT / Ingeniería Civil en Informática | Plan 3 histórico (cohortes anteriores)
-- Fuente: https://inf.uct.cl/documentos/plan-de-estudios/
INSERT INTO "careers" ("id", "university_id", "code", "name", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, u."id", 'ICI', 'Ingeniería Civil en Informática', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "universities" u WHERE u."code" = 'UCT'
ON CONFLICT ("university_id", "code") DO NOTHING;

INSERT INTO "subjects" ("id", "career_id", "code", "name", "semester", "description", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, c."id", d.code, d.name, d.semester, d.description, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES
    ('INFO1120', 'Programación I', 1, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1139', 'Programación de Robot', 1, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1122', 'Introducción a los Sistemas de Base de Datos', 1, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('MAT1184', 'Tópicos de Matemáticas para la Programación', 1, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('FIS1102', 'Física', 1, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1116', 'Mantención y Administración de Sistemas', 2, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1123', 'Programación II', 2, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1118', 'Desarrollo Web', 2, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('MAT1185', 'Álgebra para la Computación', 2, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1170', 'Taller de Integración I', 2, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('ELAC', 'Electivo Antropológico', 2, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1126', 'Programación III', 3, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1156', 'Diseño de Software', 3, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1154', 'Interconexión de Redes', 3, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1155', 'Arquitectura de Hardware', 3, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('MAT1186', 'Introducción al Cálculo', 3, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('MAT1187', 'Álgebra Lineal para la Computación', 3, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1157', 'Sistemas Inteligentes', 4, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1128', 'Interfaces de Gráfica de Usuarios', 4, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1158', 'Teoría de Grafos', 4, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('MAT1188', 'Cálculo Intermedio', 4, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1171', 'Taller de Integración II', 4, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('ELTE', 'Electivo Teológico', 4, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1163', 'Desarrollo de Aplicaciones Empresariales', 5, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('MAT1189', 'Cálculo Avanzado', 5, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1108', 'Sistemas de Computación y Plataforma Tecnológica', 5, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1159', 'Algoritmos de Optimización', 5, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('LEN1182', 'Inglés I', 5, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('EI1', 'Electivo para la Diversidad', 5, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('MAT1190', 'Ecuaciones Diferenciales', 6, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('FIS1115', 'Física Eléctrica', 6, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1164', 'Práctica Inicial', 6, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1165', 'Estadística Computacional', 6, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('LEN1183', 'Inglés II', 6, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1166', 'Taller de Integración III', 6, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('EI2', 'Electivo para la Diversidad', 6, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1167', 'Robótica', 7, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1168', 'Aseguramiento de la Información y Seguridad', 7, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1169', 'Teoría de Sistemas', 7, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1184', 'Inteligencia de Negocios', 7, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('LEN1184', 'Inglés III', 7, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('EI3', 'Electivo para la Diversidad', 7, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1185', 'Inteligencia Artificial', 8, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1186', 'Mención 1: Tópico Avanzado de Tecnologías de Información I', 8, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1187', 'Mención 1: Tópicos Avanzados de Tecnologías de Información II', 8, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1188', 'Mención 2: Tópicos Avanzados de Desarrollo de Software I', 8, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1189', 'Mención 2: Tópicos Avanzados de Desarrollo de Software II', 8, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1148', 'Teoría de la Computación', 8, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1162', 'Planificación Estratégica', 8, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1173', 'Taller de Integración IV', 8, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1191', 'Simulación', 9, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1192', 'Mención 1: Tópico Avanzado de Tecnologías de Información III', 9, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1193', 'Mención 1: Tópico Avanzado de Tecnologías de Información IV', 9, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1194', 'Mención 2: Tópicos Avanzados de Desarrollo de Software III', 9, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1195', 'Mención 2: Tópicos Avanzados de Desarrollo de Software IV', 9, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1196', 'Evaluación de Proyectos y Plan de Negocios', 9, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1190', 'Taller de Preparación para Vida Laboral', 9, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('IET1433', 'Ética Profesional', 9, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1198', 'Práctica Profesional', 10, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)'),
    ('INFO1197', 'Trabajo de Título', 10, 'Fuente: https://inf.uct.cl/documentos/plan-de-estudios/ | Plan 3 histórico (cohortes anteriores)')
) AS d(code, name, semester, description)
JOIN "universities" u ON u."code" = 'UCT'
JOIN "careers" c ON c."university_id" = u."id" AND c."code" = 'ICI'
ON CONFLICT ("career_id", "code") DO NOTHING;

-- UCT / Ingeniería Civil Industrial | Itinerario admisión 2027
-- Fuente: https://admision.uct.cl/malla-ing-civil-industrial/
INSERT INTO "careers" ("id", "university_id", "code", "name", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, u."id", 'ICIND', 'Ingeniería Civil Industrial', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "universities" u WHERE u."code" = 'UCT'
ON CONFLICT ("university_id", "code") DO NOTHING;

INSERT INTO "subjects" ("id", "career_id", "code", "name", "semester", "description", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, c."id", d.code, d.name, d.semester, d.description, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES
    ('LOCAL-S01-01', 'Álgebra', 1, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-02', 'Cálculo I', 1, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-03', 'Fundamentos de la Química', 1, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-04', 'Taller de Comunicación en Ingeniería', 1, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-05', 'Introducción a la Ingeniería', 1, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-06', 'Taller de Programación', 1, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-01', 'Álgebra Lineal', 2, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-02', 'Cálculo II', 2, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-03', 'Química General', 2, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-04', 'Física I', 2, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-05', 'Sistemas de Representación', 2, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-06', 'Electivo Antropológico Cristiano', 2, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-01', 'Termodinámica', 3, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-02', 'Cálculo III', 3, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-03', 'Química Industrial', 3, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-04', 'Modelado de Sistemas', 3, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-05', 'Inglés I', 3, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-06', 'Electivo Teológico', 3, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-01', 'Balance de Materia', 4, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-02', 'Ecuaciones Diferenciales', 4, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-03', 'Resistencia de los Materiales', 4, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-04', 'Física II', 4, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-05', 'Inglés II', 4, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-06', 'Estadística I', 4, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-01', 'Mecánica de Fluidos', 5, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-02', 'Cálculo Numérico', 5, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-03', 'Micro Economía', 5, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-04', 'Máquinas Eléctricas', 5, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-05', 'Taller de Ingeniería Industrial', 5, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-06', 'Estadística II', 5, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-01', 'Transferencia de Calor', 6, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-02', 'Macro Economía', 6, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-03', 'Gestión y Administración Industrial', 6, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-04', 'Industria, Sociedad e Interculturalidad', 6, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-05', 'Investigación de Operaciones I', 6, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-06', 'Derecho Laboral y Ambiental', 6, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-01', 'Operaciones Unitarias', 7, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-02', 'Costos y Presupuestos Industriales', 7, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-03', 'Gestión de la Cadena de Suministro', 7, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-04', 'Automatización', 7, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-05', 'Investigación de Operaciones II', 7, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-06', 'Electivo para la Diversidad', 7, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-01', 'Gestión de la Calidad', 8, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-02', 'Ingeniería Económica', 8, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-03', 'Desarrollo Organizacional y Capital Humano', 8, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-04', 'Gestión de Operaciones', 8, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-05', 'Simulación', 8, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-06', 'Práctica Industrial', 8, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-07', 'Electivo para la Diversidad', 8, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-01', 'Evaluación de Proyectos Industriales', 9, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-02', 'Finanzas Corporativas', 9, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-03', 'Gestión Ambiental y Desarrollo Sostenible', 9, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-04', 'Planificación y Control de Producción', 9, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-05', 'Gestión de Innovación y Emprendimiento', 9, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-06', 'Electivo para la Diversidad', 9, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-01', 'Sistemas de Información', 10, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-02', 'Análisis y Ciencias de Datos', 10, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-03', 'Planificación Estratégica', 10, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-04', 'Seminario de Título', 10, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-05', 'Optativo de Profundización', 10, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-06', 'Ética Profesional', 10, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S11-01', 'Práctica Profesional', 11, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S11-02', 'Trabajo de Título', 11, 'Fuente: https://admision.uct.cl/malla-ing-civil-industrial/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.')
) AS d(code, name, semester, description)
JOIN "universities" u ON u."code" = 'UCT'
JOIN "careers" c ON c."university_id" = u."id" AND c."code" = 'ICIND'
ON CONFLICT ("career_id", "code") DO NOTHING;

-- UCT / Derecho | Itinerario admisión 2027
-- Fuente: https://admision.uct.cl/malla-derecho/
INSERT INTO "careers" ("id", "university_id", "code", "name", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, u."id", 'DER', 'Derecho', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "universities" u WHERE u."code" = 'UCT'
ON CONFLICT ("university_id", "code") DO NOTHING;

INSERT INTO "subjects" ("id", "career_id", "code", "name", "semester", "description", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, c."id", d.code, d.name, d.semester, d.description, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES
    ('LOCAL-S01-01', 'Derecho Romano I', 1, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-02', 'Introducción a la Abogacía', 1, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-03', 'Bases del Derecho Público', 1, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-04', 'Filosofía', 1, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-05', 'Teoría General del Derecho', 1, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-06', 'Fuentes, Interpretación y Argumentación Jurídicas', 1, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-01', 'Derecho Romano II', 2, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-02', 'Derecho Procesal I', 2, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-03', 'Historia del Derecho', 2, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-04', 'Derecho Constitucional I', 2, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-05', 'Investigación Jurídica', 2, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-06', 'Electivo para la Diversidad', 2, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-01', 'Derecho Civil I', 3, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-02', 'Derecho Procesal II', 3, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-03', 'Derecho Penal I', 3, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-04', 'Derecho Constitucional II', 3, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-05', 'Economía y Derecho', 3, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-06', 'Electivo Antropológico Cristiano', 3, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-01', 'Derecho Civil II', 4, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-02', 'Derecho Procesal III', 4, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-03', 'Derecho Penal II', 4, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-04', 'Derecho Constitucional III', 4, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-05', 'Evaluación de Ciclo Inicial', 4, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-06', 'Derecho Comercial I', 4, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-07', 'Electivo Teológico', 4, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-01', 'Derecho Civil III', 5, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-02', 'Derecho Procesal IV', 5, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-03', 'Derecho Penal III', 5, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-04', 'Derecho Administrativo I', 5, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-05', 'Derecho Internacional Público', 5, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-06', 'Derecho Comercial II', 5, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-01', 'Derecho Civil IV', 6, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-02', 'Derecho Civil V', 6, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-03', 'Derecho Procesal Penal', 6, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-04', 'Derecho Administrativo II', 6, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-05', 'Derecho Tributario I', 6, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-06', 'Derecho Comercial III', 6, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-01', 'Derecho Civil VI', 7, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-02', 'Resolución Colaborativa de Conflictos', 7, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-03', 'Derecho Laboral I', 7, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-04', 'Filosofía del Derecho', 7, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-05', 'Derecho Tributario II', 7, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-06', 'Electivo para la Diversidad', 7, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-01', 'Derecho Civil VII', 8, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-02', 'Derecho Procesal de Familia', 8, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-03', 'Derecho Laboral II', 8, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-04', 'Negociación, Mediación y Arbitraje', 8, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-05', 'Evaluación de Ciclo Intermedio', 8, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-06', 'Seminario de Investigación', 8, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-07', 'Electivo para la Diversidad', 8, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-01', 'Clínica de Litigación', 9, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-02', 'Clínica Institucional', 9, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-03', 'Derecho de los Pueblos Indígenas', 9, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-04', 'Derecho Ambiental', 9, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-05', 'Ética Profesional', 9, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-01', 'Examen de Grado', 10, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-02', 'Electivo I', 10, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-03', 'Electivo II', 10, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-04', 'Electivo III', 10, 'Fuente: https://admision.uct.cl/malla-derecho/ | Itinerario admisión 2027 | Código interno; fuente sin código individual.')
) AS d(code, name, semester, description)
JOIN "universities" u ON u."code" = 'UCT'
JOIN "careers" c ON c."university_id" = u."id" AND c."code" = 'DER'
ON CONFLICT ("career_id", "code") DO NOTHING;

-- UFRO / Ingeniería Civil Informática | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo
-- Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf
INSERT INTO "careers" ("id", "university_id", "code", "name", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, u."id", 'ICI', 'Ingeniería Civil Informática', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "universities" u WHERE u."code" = 'UFRO'
ON CONFLICT ("university_id", "code") DO NOTHING;

INSERT INTO "subjects" ("id", "career_id", "code", "name", "semester", "description", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, c."id", d.code, d.name, d.semester, d.description, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES
    ('LOCAL-S01-01', 'Ingeniería y Sociedad', 1, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-02', 'Fundamentos de Cálculo', 1, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-03', 'Álgebra', 1, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-04', 'Introducción a la Química', 1, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-05', 'Habilidades Comunicativas en Ingeniería', 1, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-01', 'Introducción al Diseño de Ingeniería', 2, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-02', 'Cálculo en una variable', 2, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-03', 'Matemática para la Computación', 2, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-04', 'Física I', 2, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-05', 'Laboratorio de Ciencias', 2, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-01', 'Fundamentos de Ecodiseño', 3, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-02', 'Cálculo Multivariable', 3, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-03', 'Álgebra Lineal', 3, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-04', 'Física II', 3, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-05', 'Electivo de Ingeniería', 3, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-06', 'Taller de Programación', 3, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-07', 'Inglés Principiante', 3, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-01', 'Taller de Diseño de Ingeniería', 4, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-02', 'Programación Orientada a Objetos', 4, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-03', 'Ecuaciones Diferenciales', 4, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-04', 'Física III', 4, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-05', 'Taller de computación', 4, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-06', 'Electivo Formación General I', 4, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-07', 'Inglés Básico', 4, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-01', 'Economía y Finanzas Empresariales', 5, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-02', 'Probabilidad y Estadística para Ingeniería', 5, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-03', 'Bases de Datos', 5, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-04', 'Internet y Sistemas Operativos', 5, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-05', 'Algoritmos y Paradigmas', 5, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-06', 'Electivo Formación General II', 5, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-01', 'Formulación y Evaluación de Proyectos', 6, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-02', 'Ciencias de la Computación', 6, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-03', 'Taller de Bases de Datos', 6, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-04', 'Computación en la Nube', 6, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-05', 'Ingeniería de Software', 6, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-06', 'Inglés Preintermedio', 6, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-01', 'Diseño de Negocios Innovadores', 7, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-02', 'Sistemas Inteligentes', 7, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-03', 'Ingeniería de Datos', 7, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-04', 'Ciberseguridad', 7, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-05', 'Diseño de Experiencia de Usuario', 7, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-06', 'Electivo Formación General III', 7, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-07', 'Inglés Intermedio', 7, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-08', 'Examen de Suficiencia Inglés', 7, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-01', 'Taller de Empresas Tecnológicas', 8, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-02', 'Taller de Ingeniería de Datos', 8, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-03', 'Taller de IoT y Robótica', 8, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-04', 'Taller de Ingeniería de Software', 8, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-05', 'Taller Habilidades Profesionales', 8, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-06', 'Práctica de Estudios I', 8, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-01', 'Diseño proyecto de Ingeniería Informática', 9, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-02', 'Electivo de Especialidad I', 9, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-03', 'Electivo de Especialidad II', 9, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-04', 'Dirección de Proyectos', 9, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-05', 'Proyecto de Desarrollo de Software', 9, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-06', 'Electivo Formación General IV', 9, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-01', 'Capstone Multidisciplinario', 10, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-02', 'Electivo de Especialidad III', 10, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-03', 'Investigación Aplicada en Informática', 10, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-04', 'Proyecto de Integración de Informática', 10, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-05', 'Electivo de Especialidad IV', 10, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-06', 'Práctica de Estudios II', 10, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.'),
    ('LOCAL-S11-01', 'Actividad de Titulación', 11, 'Fuente: https://admision.ufro.cl/wp-content/uploads/2026/04/INGENIERIA-CIVIL-INFORMATICA.pdf | Actualización diciembre 2025; incluye actividades de inglés y prácticas ubicadas en la malla, no actividades flexibles sin semestre fijo | Código interno; fuente sin código individual.')
) AS d(code, name, semester, description)
JOIN "universities" u ON u."code" = 'UFRO'
JOIN "careers" c ON c."university_id" = u."id" AND c."code" = 'ICI'
ON CONFLICT ("career_id", "code") DO NOTHING;

-- UDEC / Ingeniería Civil Informática | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023
-- Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf
INSERT INTO "careers" ("id", "university_id", "code", "name", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, u."id", 'ICI', 'Ingeniería Civil Informática', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "universities" u WHERE u."code" = 'UDEC'
ON CONFLICT ("university_id", "code") DO NOTHING;

INSERT INTO "subjects" ("id", "career_id", "code", "name", "semester", "description", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, c."id", d.code, d.name, d.semester, d.description, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES
    ('LOCAL-S01-01', 'Física I', 1, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-02', 'Álgebra I', 1, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-03', 'Cálculo I', 1, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-04', 'Química General I', 1, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S01-05', 'Introducción a la Ingeniería Informática', 1, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-01', 'Física II', 2, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-02', 'Álgebra II', 2, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-03', 'Cálculo II', 2, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-04', 'Introducción al Desarrollo de Soluciones Informáticas', 2, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S02-05', 'Introducción a la Innovación en Ingeniería', 2, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-01', 'Cálculo III', 3, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-02', 'Ecuaciones Diferenciales Ordinarias', 3, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-03', 'Lógica', 3, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S03-04', 'Programación I', 3, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-01', 'Cálculo Numérico', 4, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-02', 'Electromagnetismo Aplicado', 4, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-03', 'Programación II', 4, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-04', 'Matemáticas Discretas', 4, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S04-05', 'Complementario I', 4, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-01', 'Estadísticas', 5, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-02', 'Mecánica y Termodinámica', 5, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-03', 'Estructura de Datos', 5, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-04', 'Electivo I', 5, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S05-05', 'Complementario II', 5, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-01', 'Economía', 6, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-02', 'Arquitectura de Computadores', 6, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-03', 'Teoría de Computación', 6, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-04', 'Base de Datos I', 6, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S06-05', 'Complementario III', 6, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-01', 'Formulación y Evaluación de Proyectos', 7, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-02', 'Sistemas Operativos', 7, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-03', 'Análisis de Algoritmos', 7, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-04', 'Electivo II', 7, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S07-05', 'Complementario IV', 7, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-01', 'Optimización I', 8, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-02', 'Gestión de Empresas', 8, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-03', 'Redes de Computadores', 8, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-04', 'Ingeniería de Software I', 8, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S08-05', 'Electivo III', 8, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-01', 'Ingeniería de Software II', 9, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-02', 'Inteligencia Artificial', 9, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-03', 'Informática y Sociedad', 9, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-04', 'Gestión Informática', 9, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-05', 'Electivo IV', 9, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-01', 'Proyecto Informático', 10, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-02', 'Memoria de Título', 10, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-03', 'Electivo V', 10, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S10-04', 'Electivo VI', 10, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S11-01', 'Electivo VII', 11, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.'),
    ('LOCAL-S11-02', 'Electivo VIII', 11, 'Fuente: https://admision.udec.cl/wp-content/uploads/2020/09/Malla-Ingenieria-C-Informatica.pdf | Malla referencial de admisión; no se confirma equivalencia exacta con decreto 2023 | Código interno; fuente sin código individual.')
) AS d(code, name, semester, description)
JOIN "universities" u ON u."code" = 'UDEC'
JOIN "careers" c ON c."university_id" = u."id" AND c."code" = 'ICI'
ON CONFLICT ("career_id", "code") DO NOTHING;

-- UACH / Ingeniería Civil en Informática | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas
-- Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708
INSERT INTO "careers" ("id", "university_id", "code", "name", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, u."id", 'ICI', 'Ingeniería Civil en Informática', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "universities" u WHERE u."code" = 'UACH'
ON CONFLICT ("university_id", "code") DO NOTHING;

INSERT INTO "subjects" ("id", "career_id", "code", "name", "semester", "description", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, c."id", d.code, d.name, d.semester, d.description, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES
    ('BAIN016', 'Álgebra para Ingeniería', 1, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN055', 'Taller de Competencias Comunicativas para Ingeniería', 1, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN069', 'Química para Ingeniería', 1, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('DYRE070', 'Educación Física y Salud', 1, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO018', 'Introducción a la Programación', 1, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO028', 'Taller de Ingeniería: Introducción a la Profesión', 1, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN027', 'Inglés Elemental para Ingeniería', 2, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN035', 'Geometría para Ingeniería', 2, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN073', 'Álgebra Lineal para Ingeniería', 2, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT12', 'OFG 1', 2, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO081', 'Programación', 2, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO084', 'Taller de Ingeniería: Programación Aplicada', 2, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO087', 'Arquitecturas de Computadores', 2, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN037', 'Cálculo I para Ingeniería', 3, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN048', 'Física General', 3, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN091', 'Estadística y Probabilidades para Ingeniería', 3, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO085', 'Estructuras de Datos y Algoritmos', 3, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO094', 'Programación Orientada a Objetos', 3, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO107', 'Bases de Datos', 3, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN045', 'Cálculo II para Ingeniería', 4, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN071', 'Ondas y Electromagnetismo', 4, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO129', 'Estructuras Discretas', 4, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO135', 'Sistemas Operativos', 4, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO149', 'Gestión Organizacional', 4, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO155', 'Taller de Ingeniería: Cierre de Ciclo', 4, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN081', 'Ecuaciones Diferenciales para Ingeniería', 5, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO164', 'Teoría de Autómatas', 5, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO177', 'Ciencia de Datos', 5, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO178', 'Ingeniería de Software', 5, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO183', 'Diseño de Interacción', 5, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO191', 'Comunicación y Redes', 5, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('BAIN087', 'Métodos Numéricos para Ingeniería', 6, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO192', 'Diseño y Análisis de Algoritmos', 6, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO194', 'Sistemas de Información', 6, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO196', 'Arquitectura de Redes y Sistemas Distribuidos', 6, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO197', 'Taller de Construcción de Software', 6, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO199', 'Inteligencia Artificial Aplicada', 6, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT100', 'Optativo de Especialización I', 7, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT101', 'Optativo de Especialización II', 7, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO203', 'Programación Funcional', 7, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO205', 'Investigación Operativa', 7, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO213', 'Diseño de Software', 7, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO215', 'Evaluación y Gestión de Proyectos', 7, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO222', 'Taller de Integración de TIC', 7, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO224', 'Práctica Inicial', 7, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT111', 'Optativo de Especialización III', 8, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT118', 'Optativo de Especialización IV', 8, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO232', 'Procesamiento del Lenguaje Natural e IA Generativa', 8, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO235', 'Sistemas de Gestión', 8, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO249', 'Taller de Ingeniería de Software', 8, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO256', 'Realidad Tecnológica Nacional', 8, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO262', 'Ciberseguridad Aplicada', 8, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO280', 'Seminario de Ética Profesional', 8, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT112', 'Optativo de Profundización I', 9, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT116', 'Optativo de Profundización II', 9, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO267', 'Modelos y Métodos de Ingeniería de Software', 9, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO269', 'Computación de Alto Rendimiento', 9, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO271', 'Tecnologías de Información para la Gestión Organizacional', 9, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO284', 'Taller de Redes y Sistemas Distribuidos', 9, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO291', 'Taller de Título', 9, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT126', 'Optativo de Profundización III', 10, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('ELECT145', 'Optativo de Profundización IV', 10, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO296', 'Práctica Profesional', 10, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas'),
    ('INFO298', 'Proyecto de Título', 10, 'Fuente: https://www.uach.cl/dw/admision/plandeestudio.php?car=1708 | Plan publicado el 28/11/2026, diez semestres tabulados; alternativas de titulación adicionales no incluidas')
) AS d(code, name, semester, description)
JOIN "universities" u ON u."code" = 'UACH'
JOIN "careers" c ON c."university_id" = u."id" AND c."code" = 'ICI'
ON CONFLICT ("career_id", "code") DO NOTHING;

-- UCH / Ingeniería Civil en Computación | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo
-- Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion
INSERT INTO "careers" ("id", "university_id", "code", "name", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, u."id", 'ICC', 'Ingeniería Civil en Computación', true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM "universities" u WHERE u."code" = 'UCH'
ON CONFLICT ("university_id", "code") DO NOTHING;

INSERT INTO "subjects" ("id", "career_id", "code", "name", "semester", "description", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, c."id", d.code, d.name, d.semester, d.description, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES
    ('MA1001', 'Introducción al Cálculo', 1, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('MA1101', 'Introducción al Álgebra', 1, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('FI1000', 'Introducción a la Física Clásica', 1, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC1000', 'Herramientas Computacionales para Ingeniería y Ciencias', 1, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CD1100', 'Desafíos de Innovación en Ingeniería y Ciencias', 1, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('BT1211', 'Aplicaciones de la Biología a la Ingeniería y Ciencias', 1, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('MA1002', 'Cálculo Diferencial e Integral', 2, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('MA1102', 'Álgebra Lineal', 2, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('FI1100', 'Introducción a la Física Moderna', 2, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC1002', 'Introducción a la Programación', 2, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CD1201', 'Proyecto de Innovación en Ingeniería y Ciencias', 2, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S02-06', 'Cursos de Formación General, Humanistas, Idiomas y Deportes', 2, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('MA2001', 'Cálculo en Varias Variables', 3, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('MA2601', 'Ecuaciones Diferenciales Ordinarias', 3, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('FI2003', 'Métodos Experimentales', 3, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('FI2001', 'Mecánica', 3, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('IQ2211', 'Química', 3, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('IN2201', 'Economía', 4, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('MA2002', 'Cálculo Avanzado y Aplicaciones', 4, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('FI2002', 'Electromagnetismo', 4, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('FI2004/IQ2212', 'Termodinámica / Termodinámica Química', 4, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CD2201', 'Módulo Interdisciplinario', 4, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S04-06', 'Cursos de Formación General, Humanistas, Idiomas y Deportes', 4, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('MA3403', 'Probabilidades y Estadística', 5, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC3501', 'Modelación y Computación Gráfica para Ingenieros', 5, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC3001', 'Algoritmos y Estructuras de Datos', 5, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC3101', 'Matemáticas Discretas para la Computación', 5, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S05-05', 'Formación Integral', 5, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('CC3201', 'Bases de Datos', 6, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC3002', 'Metodologías de Diseño y Programación', 6, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC3102', 'Teoría de la Computación', 6, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC3301', 'Programación de Software de Sistemas', 6, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S06-05', 'Electivo', 6, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('CC5205', 'Minería de Datos', 7, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC4401', 'Ingeniería de Software', 7, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC4102', 'Diseño y Análisis de Algoritmos', 7, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC4302', 'Sistemas Operativos', 7, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S07-05', 'Electivo', 7, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('CC4901', 'Práctica Profesional I', 7, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC4402', 'Formulación, Evaluación y Gestión de Proyectos', 8, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC4101', 'Lenguajes de Programación', 8, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC4303', 'Redes', 8, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S08-04', 'Electivos', 8, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('EI1090', 'Examen de Suficiencia en Inglés I', 8, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S09-01', 'Electivos de Especialidad', 9, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-02', 'Núcleo Gestión para Ingenieros', 9, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('LOCAL-S09-03', 'Formación Integral de Especialidad', 9, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('CC5901', 'Práctica Profesional II', 9, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S10-01', 'Electivos de Especialidad', 10, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('CC5402', 'Proyecto de Software', 10, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('CC6907', 'Introducción al Trabajo de Título', 10, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('LOCAL-S11-01', 'Electivo de Especialidad', 11, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo | Código interno; fuente sin código individual.'),
    ('CC6919', 'Trabajo de Título', 11, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo'),
    ('EI2090', 'Examen de Suficiencia en Inglés II', 11, 'Fuente: https://uchile.cl/carreras/4971/ingenieria-civil-en-computacion | Plan de formación publicado con admisión 2027; incluye Plan Común; grupos de electivos se representan como un registro por grupo')
) AS d(code, name, semester, description)
JOIN "universities" u ON u."code" = 'UCH'
JOIN "careers" c ON c."university_id" = u."id" AND c."code" = 'ICC'
ON CONFLICT ("career_id", "code") DO NOTHING;

COMMIT;
