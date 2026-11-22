-- =====================================================================
-- 07_operaciones_marketing.sql · Logística, devoluciones, campañas y cesta
-- dialect: mysql 8.0+
-- Técnicas: subconsultas correlacionadas evitadas con CTE, ROW_NUMBER para "primer pedido",
--           autouniones (self-join) para análisis de cesta con soporte, confianza y lift.
-- =====================================================================
SET NAMES utf8mb4;
USE novashop;

-- ---------------------------------------------------------------------
-- O1. Cumplimiento de plazos de entrega por zona
-- ---------------------------------------------------------------------
SELECT zona_envio,
       COUNT(*)                                 AS pedidos,
       ROUND(AVG(dias_entrega), 1)              AS dias_medios,
       ROUND(100 * AVG(entrega_tarde), 1)       AS pct_fuera_de_plazo,
       ROUND(100 * AVG(con_devolucion), 1)      AS pct_con_devolucion
FROM vw_pedidos
GROUP BY zona_envio
ORDER BY pct_fuera_de_plazo DESC;

-- ---------------------------------------------------------------------
-- O2. ¿Cuesta dinero llegar tarde? Devoluciones según plazo, por categoría
-- ---------------------------------------------------------------------
SELECT l.categoria,
       ROUND(100 * SUM(CASE WHEN p.entrega_tarde = 0 THEN l.unidades_devueltas END)
                 / SUM(CASE WHEN p.entrega_tarde = 0 THEN l.cantidad END), 1) AS devolucion_a_tiempo_pct,
       ROUND(100 * SUM(CASE WHEN p.entrega_tarde = 1 THEN l.unidades_devueltas END)
                 / SUM(CASE WHEN p.entrega_tarde = 1 THEN l.cantidad END), 1) AS devolucion_tarde_pct
FROM vw_lineas l
JOIN vw_pedidos p ON p.pedido_id = l.pedido_id
GROUP BY l.categoria
ORDER BY devolucion_tarde_pct DESC;

-- ---------------------------------------------------------------------
-- O3. Efecto de la PRIMERA experiencia de entrega en la recompra
-- ---------------------------------------------------------------------
WITH numerados AS (
    SELECT cliente_id,
           fecha_pedido,
           entrega_tarde,
           ROW_NUMBER() OVER (PARTITION BY cliente_id ORDER BY fecha_pedido) AS n_pedido,
           COUNT(*)     OVER (PARTITION BY cliente_id)                       AS total_pedidos
    FROM vw_pedidos
)
SELECT CASE entrega_tarde WHEN 1 THEN 'Primer pedido fuera de plazo' ELSE 'Primer pedido a tiempo' END AS primera_experiencia,
       COUNT(*)                                    AS clientes,
       ROUND(100 * AVG(total_pedidos > 1), 1)      AS pct_vuelven_a_comprar,
       ROUND(AVG(total_pedidos), 2)                AS pedidos_medios
FROM numerados
WHERE n_pedido = 1
  AND fecha_pedido < '2025-07-01'      -- al menos 6 meses para poder repetir
GROUP BY entrega_tarde;

-- ---------------------------------------------------------------------
-- O4. Motivos de devolución por categoría (% sobre las devoluciones de la categoría)
-- ---------------------------------------------------------------------
SELECT c.categoria,
       COUNT(*)                                                                         AS devoluciones,
       ROUND(100 * AVG(d.motivo = 'talla/ajuste'), 1)                                   AS talla_ajuste_pct,
       ROUND(100 * AVG(d.motivo = 'defectuoso'), 1)                                     AS defectuoso_pct,
       ROUND(100 * AVG(d.motivo = 'no cumple expectativas'), 1)                         AS expectativas_pct,
       ROUND(100 * AVG(d.motivo = 'llegó tarde'), 1)                                    AS llego_tarde_pct,
       ROUND(100 * AVG(d.motivo = 'error en pedido'), 1)                                AS error_pedido_pct,
       ROUND(SUM(d.importe_reembolsado))                                                AS reembolsado_eur
FROM devoluciones d
JOIN vw_pedidos_validos p ON p.pedido_id = d.pedido_id
JOIN lineas_pedido lp     ON lp.pedido_id = d.pedido_id AND lp.linea = d.linea
JOIN productos pr         ON pr.producto_id = lp.producto_id
JOIN categorias c         ON c.categoria_id = pr.categoria_id
GROUP BY c.categoria
ORDER BY reembolsado_eur DESC;

-- ---------------------------------------------------------------------
-- M1. Rentabilidad de las campañas
--     ROAS = ingreso atribuido / inversión. ROI = (margen atribuido - inversión) / inversión.
--     Atribución simple: pedidos que usaron el código de la campaña.
-- ---------------------------------------------------------------------
WITH atribuido AS (
    SELECT campana_id,
           COUNT(*)          AS pedidos,
           SUM(ingreso_neto) AS ingreso,
           SUM(margen_bruto) AS margen
    FROM vw_pedidos
    WHERE campana_id IS NOT NULL
    GROUP BY campana_id
)
SELECT ca.nombre,
       cn.canal,
       ca.descuento_pct,
       ROUND(ca.inversion)                                  AS inversion_eur,
       a.pedidos,
       ROUND(a.ingreso)                                     AS ingreso_eur,
       ROUND(a.margen)                                      AS margen_eur,
       ROUND(a.ingreso / ca.inversion, 2)                   AS roas,
       ROUND(100 * (a.margen - ca.inversion) / ca.inversion, 1) AS roi_pct
FROM campanas ca
JOIN canales_adquisicion cn ON cn.canal_id = ca.canal_id
LEFT JOIN atribuido a       ON a.campana_id = ca.campana_id
ORDER BY roi_pct DESC;

-- ---------------------------------------------------------------------
-- M2. Resumen por tipo de campaña (agrupa los 3 años)
-- ---------------------------------------------------------------------
WITH atribuido AS (
    SELECT campana_id,
           SUM(ingreso_neto) AS ingreso,
           SUM(margen_bruto) AS margen
    FROM vw_pedidos
    WHERE campana_id IS NOT NULL
    GROUP BY campana_id
)
SELECT TRIM(REGEXP_REPLACE(ca.nombre, '[0-9]{4}$', ''))       AS tipo_campana,
       ROUND(SUM(ca.inversion))                              AS inversion_eur,
       ROUND(SUM(a.ingreso))                                 AS ingreso_eur,
       ROUND(SUM(a.margen))                                  AS margen_eur,
       ROUND(100 * (SUM(a.margen) - SUM(ca.inversion)) / SUM(ca.inversion), 1) AS roi_pct
FROM campanas ca
LEFT JOIN atribuido a ON a.campana_id = ca.campana_id
GROUP BY tipo_campana
ORDER BY roi_pct DESC;

-- ---------------------------------------------------------------------
-- M3. Análisis de cesta: tipos de producto que se compran juntos
--     soporte   = % de pedidos que contienen ambos
--     confianza = P(B | A)
--     lift      = confianza / P(B)   (> 1 = se compran juntos más de lo esperado)
-- ---------------------------------------------------------------------
WITH tipos AS (
    -- tipo de producto = nombre sin marca ni número (p. ej. "Smartphone Nova 01" -> "Smartphone")
    SELECT DISTINCT
           l.pedido_id,
           TRIM(REGEXP_REPLACE(l.producto, ' [^ ]+ [0-9]{2}$', '')) AS tipo
    FROM vw_lineas l
),
total AS (
    SELECT COUNT(DISTINCT pedido_id) AS n FROM tipos
),
frecuencia AS (
    SELECT tipo,
           COUNT(*) AS pedidos_con_tipo
    FROM tipos
    GROUP BY tipo
),
pares AS (
    SELECT a.tipo     AS tipo_a,
           b.tipo     AS tipo_b,
           COUNT(*)   AS pedidos_juntos
    FROM tipos a
    JOIN tipos b
      ON b.pedido_id = a.pedido_id
     AND b.tipo <> a.tipo
    GROUP BY a.tipo, b.tipo
    HAVING COUNT(*) >= 30
)
SELECT p.tipo_a                                                   AS si_compra,
       p.tipo_b                                                   AS tambien_compra,
       p.pedidos_juntos,
       ROUND(100 * p.pedidos_juntos / t.n, 2)                     AS soporte_pct,
       ROUND(100 * p.pedidos_juntos / fa.pedidos_con_tipo, 1)     AS confianza_pct,
       ROUND((p.pedidos_juntos / fa.pedidos_con_tipo) / (fb.pedidos_con_tipo / t.n), 1) AS lift
FROM pares p
JOIN frecuencia fa ON fa.tipo = p.tipo_a
JOIN frecuencia fb ON fb.tipo = p.tipo_b
CROSS JOIN total t
ORDER BY lift DESC
LIMIT 12;
