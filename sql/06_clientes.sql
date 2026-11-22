-- =====================================================================
-- 06_clientes.sql · ¿Quiénes son nuestros clientes y cuánto valen?
-- dialect: mysql 8.0+
-- Técnicas: segmentación RFM con NTILE, cohortes de retención con pivote condicional,
--           LEAD para tiempo entre compras, CTE recursiva para calendario, LTV por canal.
-- Fecha de referencia del análisis: 31/12/2025 (cierre del periodo).
-- =====================================================================
SET NAMES utf8mb4;
USE novashop;
SET @fecha_corte = '2025-12-31';

-- ---------------------------------------------------------------------
-- C1. Segmentación RFM (Recencia, Frecuencia, Valor monetario)
-- ---------------------------------------------------------------------
WITH base AS (
    SELECT cliente_id,
           DATEDIFF(@fecha_corte, MAX(fecha_pedido)) AS recencia_dias,
           COUNT(*)                                  AS frecuencia,
           SUM(ingreso_neto)                         AS valor
    FROM vw_pedidos
    GROUP BY cliente_id
),
puntuado AS (
    SELECT base.*,
           NTILE(5) OVER (ORDER BY recencia_dias DESC) AS r,   -- 5 = compró hace poco
           NTILE(5) OVER (ORDER BY frecuencia ASC)     AS f,   -- 5 = compra mucho
           NTILE(5) OVER (ORDER BY valor ASC)          AS m    -- 5 = gasta mucho
    FROM base
),
segmentado AS (
    SELECT puntuado.*,
           CASE
               WHEN r >= 4 AND f >= 4 AND m >= 4 THEN '1. Campeones'
               WHEN r >= 3 AND f >= 3              THEN '2. Leales'
               WHEN r >= 4 AND f <= 2              THEN '3. Nuevos prometedores'
               WHEN r <= 2 AND f >= 3              THEN '4. En riesgo'
               WHEN r <= 2 AND f <= 2 AND m >= 4   THEN '5. Grandes compradores dormidos'
               ELSE '6. Ocasionales / perdidos'
           END AS segmento
    FROM puntuado
)
SELECT segmento,
       COUNT(*)                                              AS clientes,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)      AS pct_clientes,
       ROUND(AVG(recencia_dias))                             AS recencia_media_dias,
       ROUND(AVG(frecuencia), 1)                             AS pedidos_medios,
       ROUND(AVG(valor))                                     AS valor_medio_eur,
       ROUND(100 * SUM(valor) / SUM(SUM(valor)) OVER (), 1)  AS pct_ingresos
FROM segmentado
GROUP BY segmento
ORDER BY segmento;

-- ---------------------------------------------------------------------
-- C2. Concentración: ¿qué parte de los ingresos aporta el 10 % / 20 % de mejores clientes?
-- ---------------------------------------------------------------------
WITH valor AS (
    SELECT cliente_id,
           SUM(ingreso_neto) AS ingreso
    FROM vw_pedidos
    GROUP BY cliente_id
),
deciles AS (
    SELECT ingreso,
           NTILE(10) OVER (ORDER BY ingreso DESC) AS decil
    FROM valor
)
SELECT decil,
       COUNT(*)                                                   AS clientes,
       ROUND(SUM(ingreso))                                        AS ingreso_eur,
       ROUND(100 * SUM(SUM(ingreso)) OVER (ORDER BY decil) / SUM(SUM(ingreso)) OVER (), 1) AS pct_ingresos_acumulado
FROM deciles
GROUP BY decil
ORDER BY decil;

-- ---------------------------------------------------------------------
-- C3. Cohortes de retención: % de clientes de cada cohorte (mes de 1ª compra)
--     que vuelve a comprar N meses después. Pivote con agregación condicional.
--     NULL = todavía no han pasado N meses desde la cohorte.
-- ---------------------------------------------------------------------
WITH primera AS (
    SELECT cliente_id,
           MIN(mes) AS cohorte
    FROM vw_pedidos
    GROUP BY cliente_id
),
actividad AS (
    SELECT DISTINCT
           p.cliente_id,
           pr.cohorte,
           TIMESTAMPDIFF(MONTH, pr.cohorte, p.mes) AS mes_relativo
    FROM vw_pedidos p
    JOIN primera pr ON pr.cliente_id = p.cliente_id
),
tamano AS (
    SELECT cohorte,
           COUNT(*) AS clientes
    FROM primera
    GROUP BY cohorte
)
SELECT DATE_FORMAT(a.cohorte, '%Y-%m')                                                       AS cohorte,
       t.clientes,
       CASE WHEN DATE_ADD(a.cohorte, INTERVAL 1 MONTH) <= @fecha_corte
            THEN ROUND(100 * COUNT(DISTINCT CASE WHEN mes_relativo = 1  THEN cliente_id END) / t.clientes, 1)
       END                                                                                   AS m1,
       CASE WHEN DATE_ADD(a.cohorte, INTERVAL 2 MONTH) <= @fecha_corte
            THEN ROUND(100 * COUNT(DISTINCT CASE WHEN mes_relativo = 2  THEN cliente_id END) / t.clientes, 1)
       END                                                                                   AS m2,
       CASE WHEN DATE_ADD(a.cohorte, INTERVAL 3 MONTH) <= @fecha_corte
            THEN ROUND(100 * COUNT(DISTINCT CASE WHEN mes_relativo = 3  THEN cliente_id END) / t.clientes, 1)
       END                                                                                   AS m3,
       CASE WHEN DATE_ADD(a.cohorte, INTERVAL 6 MONTH) <= @fecha_corte
            THEN ROUND(100 * COUNT(DISTINCT CASE WHEN mes_relativo = 6  THEN cliente_id END) / t.clientes, 1)
       END                                                                                   AS m6,
       CASE WHEN DATE_ADD(a.cohorte, INTERVAL 9 MONTH) <= @fecha_corte
            THEN ROUND(100 * COUNT(DISTINCT CASE WHEN mes_relativo = 9  THEN cliente_id END) / t.clientes, 1)
       END                                                                                   AS m9,
       CASE WHEN DATE_ADD(a.cohorte, INTERVAL 12 MONTH) <= @fecha_corte
            THEN ROUND(100 * COUNT(DISTINCT CASE WHEN mes_relativo = 12 THEN cliente_id END) / t.clientes, 1)
       END                                                                                   AS m12
FROM actividad a
JOIN tamano t ON t.cohorte = a.cohorte
GROUP BY a.cohorte, t.clientes
ORDER BY a.cohorte;

-- ---------------------------------------------------------------------
-- C4. Valor del cliente por canal de adquisición (LTV a 12 meses)
--     Solo cohortes con 12 meses completos de historia para comparar en igualdad.
-- ---------------------------------------------------------------------
WITH primera AS (
    SELECT cliente_id,
           MIN(fecha_pedido) AS primera_compra
    FROM vw_pedidos
    GROUP BY cliente_id
),
ltv AS (
    SELECT pr.cliente_id,
           COUNT(*)            AS pedidos_12m,
           SUM(p.ingreso_neto) AS ingreso_12m,
           SUM(p.margen_bruto) AS margen_12m
    FROM primera pr
    JOIN vw_pedidos p
      ON p.cliente_id = pr.cliente_id
     AND p.fecha_pedido < DATE_ADD(pr.primera_compra, INTERVAL 12 MONTH)
    WHERE pr.primera_compra < DATE_SUB(@fecha_corte, INTERVAL 12 MONTH)
    GROUP BY pr.cliente_id
)
SELECT ca.canal,
       COUNT(*)                                 AS clientes,
       ROUND(AVG(l.pedidos_12m), 2)             AS pedidos_12m,
       ROUND(AVG(l.ingreso_12m))                AS ltv_ingreso_12m_eur,
       ROUND(AVG(l.margen_12m))                 AS ltv_margen_12m_eur,
       ROUND(100 * AVG(l.pedidos_12m > 1), 1)   AS pct_repiten
FROM ltv l
JOIN clientes c            ON c.cliente_id = l.cliente_id
JOIN canales_adquisicion ca ON ca.canal_id = c.canal_id
GROUP BY ca.canal
ORDER BY ltv_margen_12m_eur DESC;

-- ---------------------------------------------------------------------
-- C5. Conversión del registro a la primera compra por canal
-- ---------------------------------------------------------------------
WITH compradores AS (
    SELECT DISTINCT cliente_id
    FROM vw_pedidos
)
SELECT ca.canal,
       COUNT(*)                                       AS registrados,
       COUNT(co.cliente_id)                           AS compradores,
       ROUND(100 * COUNT(co.cliente_id) / COUNT(*), 1) AS conversion_pct
FROM clientes c
JOIN canales_adquisicion ca ON ca.canal_id = c.canal_id
LEFT JOIN compradores co    ON co.cliente_id = c.cliente_id
GROUP BY ca.canal
ORDER BY conversion_pct DESC;

-- ---------------------------------------------------------------------
-- C6. Tiempo entre la 1ª y la 2ª compra (LEAD)
-- ---------------------------------------------------------------------
WITH secuencia AS (
    SELECT cliente_id,
           fecha_pedido,
           ROW_NUMBER() OVER (PARTITION BY cliente_id ORDER BY fecha_pedido)  AS n_pedido,
           LEAD(fecha_pedido) OVER (PARTITION BY cliente_id ORDER BY fecha_pedido) AS siguiente
    FROM vw_pedidos
)
SELECT CASE
           WHEN siguiente IS NULL                           THEN 'Sin 2ª compra'
           WHEN DATEDIFF(siguiente, fecha_pedido) <= 30     THEN '0-30 días'
           WHEN DATEDIFF(siguiente, fecha_pedido) <= 90     THEN '31-90 días'
           WHEN DATEDIFF(siguiente, fecha_pedido) <= 180    THEN '91-180 días'
           ELSE 'Más de 180 días'
       END                                              AS tiempo_hasta_2a_compra,
       COUNT(*)                                         AS clientes,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct
FROM secuencia
WHERE n_pedido = 1
GROUP BY tiempo_hasta_2a_compra
ORDER BY MIN(COALESCE(DATEDIFF(siguiente, fecha_pedido), 9999));

-- ---------------------------------------------------------------------
-- C7. Ingresos de clientes nuevos vs recurrentes por trimestre
--     CTE recursiva para generar el calendario completo de trimestres.
-- ---------------------------------------------------------------------
WITH RECURSIVE calendario AS (
    SELECT DATE('2023-01-01') AS trimestre
    UNION ALL
    SELECT DATE_ADD(trimestre, INTERVAL 3 MONTH)
    FROM calendario
    WHERE trimestre < '2025-10-01'
),
primera AS (
    SELECT cliente_id,
           MIN(fecha_pedido) AS primera_compra
    FROM vw_pedidos
    GROUP BY cliente_id
),
pedidos_tipo AS (
    SELECT MAKEDATE(YEAR(p.fecha_pedido), 1) + INTERVAL (QUARTER(p.fecha_pedido) - 1) QUARTER AS trimestre,
           CASE WHEN p.fecha_pedido = pr.primera_compra THEN 'nuevo' ELSE 'recurrente' END   AS tipo,
           p.ingreso_neto
    FROM vw_pedidos p
    JOIN primera pr ON pr.cliente_id = p.cliente_id
)
SELECT CONCAT(YEAR(c.trimestre), '-T', QUARTER(c.trimestre))                         AS trimestre,
       ROUND(COALESCE(SUM(CASE WHEN tipo = 'nuevo'      THEN ingreso_neto END), 0))   AS ingreso_nuevos,
       ROUND(COALESCE(SUM(CASE WHEN tipo = 'recurrente' THEN ingreso_neto END), 0))   AS ingreso_recurrentes,
       ROUND(100 * SUM(CASE WHEN tipo = 'recurrente' THEN ingreso_neto END) / SUM(ingreso_neto), 1) AS pct_recurrente
FROM calendario c
LEFT JOIN pedidos_tipo pt ON pt.trimestre = c.trimestre
GROUP BY c.trimestre
ORDER BY c.trimestre;
