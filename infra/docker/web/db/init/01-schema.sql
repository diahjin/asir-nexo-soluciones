CREATE TABLE IF NOT EXISTS incidencias (
    id        SERIAL PRIMARY KEY,
    titulo    TEXT NOT NULL,
    estado    TEXT NOT NULL DEFAULT 'abierta'
              CHECK (estado IN ('abierta', 'en_curso', 'cerrada')),
    creada_en TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO incidencias (titulo, estado) VALUES
  ('Alta de usuario en AD', 'cerrada'),
  ('Revisar backup de Nextcloud', 'en_curso'),
  ('Actualizar certificado del proxy', 'abierta')
ON CONFLICT DO NOTHING;
