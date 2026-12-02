-- ApuntesUCT: ampliación de asociaciones docentes a cinco universidades.
-- Docencia histórica documentada; no constituye horario vigente o futuro.
-- UCT: asociaciones informadas por estudiante; correos profesionales publicados.
-- Guido Mellado Bravo: asociación con INFO1156 Diseño de Software confirmada por estudiante UCT.
-- Otros ramos de redes: pendientes de especificar. Conserva datos previos.
-- Incluye las filas de UCH de la migración anterior; seguro si ya se aplicó.
-- Fuentes y periodos constan en las filas de esta migración, no en el modelo.
BEGIN;
CREATE TEMP TABLE catalog_teacher_multi_import (
    university_code TEXT NOT NULL,
    career_code TEXT NOT NULL,
    subject_code TEXT NOT NULL,
    subject_name TEXT NOT NULL,
    email TEXT NOT NULL,
    name TEXT NOT NULL,
    source_url TEXT NOT NULL,
    evidence_note TEXT NOT NULL,
    PRIMARY KEY (university_code, career_code, subject_code, email)
) ON COMMIT DROP;
INSERT INTO catalog_teacher_multi_import VALUES
('UCH', 'ICC', 'CC1002', 'Introducción a la Programación', 'bebustos@dcc.uchile.cl', 'Benjamín Bustos', 'https://www.dcc.uchile.cl/pregrado/academico/bebustos/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC4102', 'Diseño y Análisis de Algoritmos', 'bebustos@dcc.uchile.cl', 'Benjamín Bustos', 'https://www.dcc.uchile.cl/pregrado/academico/bebustos/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC6919', 'Trabajo de Título', 'bebustos@dcc.uchile.cl', 'Benjamín Bustos', 'https://www.dcc.uchile.cl/pregrado/academico/bebustos/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC1000', 'Herramientas Computacionales para Ingeniería y Ciencias', 'egodoy@dcc.uchile.cl', 'Eduardo Godoy', 'https://www.dcc.uchile.cl/pregrado/academico/egodoy/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC1002', 'Introducción a la Programación', 'egodoy@dcc.uchile.cl', 'Eduardo Godoy', 'https://www.dcc.uchile.cl/pregrado/academico/egodoy/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC3201', 'Bases de Datos', 'egodoy@dcc.uchile.cl', 'Eduardo Godoy', 'https://www.dcc.uchile.cl/pregrado/academico/egodoy/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC6919', 'Trabajo de Título', 'egodoy@dcc.uchile.cl', 'Eduardo Godoy', 'https://www.dcc.uchile.cl/pregrado/academico/egodoy/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC1000', 'Herramientas Computacionales para Ingeniería y Ciencias', 'nbaloian@dcc.uchile.cl', 'Nelson Baloian', 'https://dcc.uchile.cl/pregrado/academico/nboloian/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC1002', 'Introducción a la Programación', 'nbaloian@dcc.uchile.cl', 'Nelson Baloian', 'https://dcc.uchile.cl/pregrado/academico/nboloian/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC3001', 'Algoritmos y Estructuras de Datos', 'nbaloian@dcc.uchile.cl', 'Nelson Baloian', 'https://dcc.uchile.cl/pregrado/academico/nboloian/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC3001', 'Algoritmos y Estructuras de Datos', 'ppoblete@dcc.uchile.cl', 'Patricio Poblete', 'https://www.dcc.uchile.cl/pregrado/academico/ppoblete/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC3001', 'Algoritmos y Estructuras de Datos', 'isipiran@dcc.uchile.cl', 'Iván Sipirán', 'https://web.dcc.uchile.cl/pregrado/academico/isipiran/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC3201', 'Bases de Datos', 'ahogan@dcc.uchile.cl', 'Aidan Hogan', 'https://web.dcc.uchile.cl/pregrado/academico/ahogan/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC6919', 'Trabajo de Título', 'ahogan@dcc.uchile.cl', 'Aidan Hogan', 'https://web.dcc.uchile.cl/pregrado/academico/ahogan/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC3301', 'Programación de Software de Sistemas', 'nlehmann@dcc.uchile.cl', 'Nicolás Lehmann', 'https://www.dcc.uchile.cl/pregrado/academico/nlehmann/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC6919', 'Trabajo de Título', 'nlehmann@dcc.uchile.cl', 'Nicolás Lehmann', 'https://www.dcc.uchile.cl/pregrado/academico/nlehmann/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC3301', 'Programación de Software de Sistemas', 'lmateu@dcc.uchile.cl', 'Luis Mateu', 'https://dcc.uchile.cl/pregrado/academico/lmateu/', 'Docencia registrada 2026, según carga anterior'),
('UCH', 'ICC', 'CC4302', 'Sistemas Operativos', 'lmateu@dcc.uchile.cl', 'Luis Mateu', 'https://dcc.uchile.cl/pregrado/academico/lmateu/', 'Docencia registrada 2026, según carga anterior'),
('UFRO', 'ICI', 'LOCAL-S05-05', 'Algoritmos y Paradigmas', 'ccares@ufro.cl', 'Carlos Cares Gallardo', 'https://campusvirtual.ufro.cl/course/info.php?id=9139', 'Curso publicado en Campus Virtual, periodo no confirmado; correo publicado en https://www.researchgate.net/publication/228585462_Influencia_de_Paradigmas_de_Gestion_de_Proyectos_en_CMMI'),
('UDEC', 'ICI', 'LOCAL-S01-05', 'Introducción a la Ingeniería Informática', 'ppinacho@udec.cl', 'Pedro Pinacho D.', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S03-04', 'Programación I', 'jfuentess@udec.cl', 'José Fuentes Sepúlveda', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S03-03', 'Lógica', 'piercerulo@udec.cl', 'Pierluigi Cerulo', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S05-03', 'Estructura de Datos', 'jfuentess@udec.cl', 'José Fuentes Sepúlveda', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S07-03', 'Análisis de Algoritmos', 'cecihernandez@udec.cl', 'Cecilia Hernández R.', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S08-03', 'Redes de Computadores', 'hugarces@udec.cl', 'Hugo Garcés', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S09-01', 'Ingeniería de Software II', 'gonzalorojas@udec.cl', 'Gonzalo Rojas D.', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S09-02', 'Inteligencia Artificial', 'jugodoy@udec.cl', 'Julio Godoy del C.', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S09-03', 'Informática y Sociedad', 'emendez@udec.cl', 'Eduardo Méndez O.', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UDEC', 'ICI', 'LOCAL-S09-04', 'Gestión Informática', 'mvaras@udec.cl', 'Marcela Varas C.', 'https://www2.inf.udec.cl/asignaturas.html', 'Oferta 2024-1; correo: https://fi.udec.cl/pregrado/ingenieria-civil-informatica/academicos/'),
('UACH', 'ICI', 'INFO081', 'Programación', 'yun.huang@inf.uach.cl', 'Yun Huang', 'https://informatica.uach.cl/equipo/yun-huang/', 'Docencia histórica de asignatura conservada en plan 2027; no confirma docente futuro'),
('UACH', 'ICI', 'INFO085', 'Estructuras de Datos y Algoritmos', 'mmaza@uach.cl', 'María Eliana de la Maza Werner', 'https://informatica.uach.cl/equipo/maria-eliana-de-la-maza-werner/', 'Docencia histórica de asignatura conservada en plan 2027; no confirma docente futuro'),
('UACH', 'ICI', 'INFO280', 'Seminario de Ética Profesional', 'tletelier@inf.uach.cl', 'Tania Letelier Santibañez', 'https://informatica.uach.cl/equipo/tania-letelier-santibanez/', 'Docencia histórica de asignatura conservada en plan 2027; no confirma docente futuro'),
('UCT', 'ICI', 'INFO1157', 'Sistemas Inteligentes', 'lcaro@uct.cl', 'Luis Alberto Caro Saldivia', 'https://inf.uct.cl/academicos/luis-caro-saldivia/', 'Asociación docente informada por estudiante UCT; fuente enlazada respalda identidad o correo, no asignación de curso'),
('UCT', 'ICI', 'INFO1155', 'Arquitectura de Hardware', 'lcaro@uct.cl', 'Luis Alberto Caro Saldivia', 'https://inf.uct.cl/academicos/luis-caro-saldivia/', 'Asociación docente informada por estudiante UCT; fuente enlazada respalda identidad o correo, no asignación de curso'),
('UCT', 'ICI', 'INFO1128', 'Interfaces de Gráfica de Usuarios', 'lcaro@uct.cl', 'Luis Alberto Caro Saldivia', 'https://inf.uct.cl/academicos/luis-caro-saldivia/', 'Asociación docente informada por estudiante UCT; fuente enlazada respalda identidad o correo, no asignación de curso'),
('UCT', 'ICI', 'INFO1154', 'Interconexión de Redes', 'mvillanueva@uct.cl', 'Mario Augusto Villanueva Alveal', 'https://inf.uct.cl/academicos/mario-villanueva-alveal/', 'Asociación docente informada por estudiante UCT; fuente enlazada respalda identidad o correo, no asignación de curso'),
('UCT', 'ICI', 'INFO1171', 'Taller de Integración II', 'ilincolao@uct.cl', 'Ignacio Lincolao Venegas', 'https://www.researchgate.net/publication/375686091_An_ad-hoc_algorithm_to_find_the_minimum_winning_coalition', 'Asociación docente informada por estudiante UCT; fuente enlazada respalda identidad o correo, no asignación de curso'),
('UCT', 'ICI', 'INFO1156', 'Diseño de Software', 'gmellado@uct.cl', 'Guido Mellado Bravo', 'https://inf.uct.cl/academicos/guido-mellado-bravo/', 'Asociación docente confirmada por estudiante UCT; fuente enlazada respalda identidad y correo, no asignación de curso');

-- Resolver por la clave universidad/carrera/código: los códigos LOCAL se repiten.
-- Nombres y estados previos se conservan, igual que en la carga del catálogo.
-- Una asignatura inactiva puede conservar asociaciones históricas sin reactivarse.
DO $$
DECLARE missing TEXT;
BEGIN
    SELECT string_agg(DISTINCT d.university_code || '/' || d.career_code || '/' || d.subject_code, ', ')
    INTO missing
    FROM catalog_teacher_multi_import d
    WHERE NOT EXISTS (
        SELECT 1 FROM "subjects" s
        JOIN "careers" c ON c."id" = s."career_id"
        JOIN "universities" u ON u."id" = c."university_id"
        WHERE u."code" = d.university_code AND c."code" = d.career_code
          AND s."code" = d.subject_code
    );
    IF missing IS NOT NULL THEN
        RAISE EXCEPTION 'Faltan asignaturas para las claves del catálogo: %', missing;
    END IF;
END $$;

INSERT INTO "professors" ("id", "name", "email", "active", "created_at", "updated_at")
SELECT gen_random_uuid()::text, d.name, d.email, true, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (SELECT DISTINCT email, name FROM catalog_teacher_multi_import) d
ON CONFLICT ("email") DO NOTHING;

INSERT INTO "_ProfessorToSubject" ("A", "B")
SELECT p."id", s."id"
FROM catalog_teacher_multi_import d
JOIN "professors" p ON p."email" = d.email
JOIN "universities" u ON u."code" = d.university_code
JOIN "careers" c ON c."university_id" = u."id" AND c."code" = d.career_code
JOIN "subjects" s ON s."career_id" = c."id" AND s."code" = d.subject_code
ON CONFLICT ("A", "B") DO NOTHING;
COMMIT;
