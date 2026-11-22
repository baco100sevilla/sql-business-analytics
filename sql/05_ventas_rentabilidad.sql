-- =====================================================================
-- 05_ventas_rentabilidad.sql · ¿Cuánto vendemos y cuánto ganamos?
-- dialect: mysql 8.0+
-- Técnicas: CTE, funciones de ventana (LAG, SUM OVER, AVG OVER ROWS, DENSE_RANK),
--           agregación condicional, porcentajes sobre el total.
-- =====================================================================
SET NAMES utf8mb4;
USE novashop;

-- ---------------------------------------------------------------------
-- P1. KPIs anuales y crecimiento interanual
-- ---------------------------------------------------------------------
WITH anual AS (
    SELECT YEAR(fecha_pedido)                         AS anio,
           COUNT(*)                                   AS pedidos,
           COUNT(DISTINCT cliente_id)                 AS clientes_activos,
           SUM(ingreso_neto)                          AS ingreso_neto,
           SUM(margen_bruto)                          AS margen_bruto,
           AVG(importe_vendido)                       AS ticket_medio,
           AVG(con_devolucion)                        AS tasa_pedidos_con_devolucion
    FROM vw_pedidos
    GROUP BY YEAR(fecha_pedido)
)
SELECT anio,
       pedidos,
       clientes_activos,
       ROUND(ingreso_neto)                                                    AS ingreso_neto_eur,
       ROUND(100 * (ingreso_neto / LAG(ingreso_neto) OVER (ORDER BY anio) - 1), 1) AS crecimiento_pct,
       ROUND(margen_bruto)                                                    AS margen_bruto_eur,
       ROUND(100 * margen_bruto / ingreso_neto, 1)                            AS margen_pct,
       ROUND(ticket_medio, 2)                                                 AS ticket_medio_eur,
       ROUND(pedidos / clientes_activos, 2)                                   AS pedidos_por_cliente,
       ROUND(100 * tasa_pedidos_con_devolucion, 1)                            AS pct_pedidos_con_devolucion
FROM anual
ORDER BY anio;

-- ---------------------------------------------------------------------
-- P2. Evolución mensual: variación mensual, interanual, media móvil y acumulado del año
-- ---------------------------------------------------------------------
WITH mensual AS (
    SELECT mes,
           SUM(ingreso_neto) AS ingreso,
           SUM(margen_bruto) AS margen,
           COUNT(*)          AS pedidos
    FROM vw_pedidos
    GROUP BY mes
)
SELECT mes,
       pedidos,
       ROUND(ingreso)                                                               AS ingreso_eur,
       ROUND(100 * (ingreso / LAG(ingreso, 1)  OVER (ORDER BY mes) - 1), 1)          AS var_mensual_pct,
       ROUND(100 * (ingreso / LAG(ingreso, 12) OVER (ORDER BY mes) - 1), 1)          AS var_interanual_pct,
       ROUND(AVG(ingreso) OVER (ORDER BY mes ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)) AS media_movil_3m,
       ROUND(SUM(ingreso) OVER (PARTITION BY YEAR(mes) ORDER BY mes))                AS acumulado_anio,
       ROUND(100 * margen / ingreso, 1)                                             AS margen_pct
FROM mensual
ORDER BY mes;

-- ---------------------------------------------------------------------
-- P3. Estacionalidad sin el efecto del crecimiento (método de razón a la media móvil)
--     índice = ingreso del mes / media móvil centrada de 12 meses.
--     > 1 = mes por encima de la tendencia; < 1 = por debajo.
-- ---------------------------------------------------------------------
WITH mensual AS (
    SELECT mes,
           SUM(ingreso_neto) AS ingreso
    FROM vw_pedidos
    GROUP BY mes
),
tendencia AS (
    SELECT mes,
           ingreso,
           AVG(ingreso) OVER (ORDER BY mes ROWS BETWEEN 6 PRECEDING AND 5 FOLLOWING) AS media_12m,
           COUNT(*)     OVER (ORDER BY mes ROWS BETWEEN 6 PRECEDING AND 5 FOLLOWING) AS meses_ventana
    FROM mensual
)
SELECT MONTH(mes)                         AS mes,
       ROUND(AVG(ingreso / media_12m), 2) AS indice_estacional,
       COUNT(*)                           AS anios_con_dato
FROM tendencia
WHERE meses_ventana = 12          -- solo meses con ventana completa
GROUP BY MONTH(mes)
ORDER BY mes;

-- ---------------------------------------------------------------------
-- P4. Rentabilidad por categoría: ¿quién aporta ingresos y quién aporta margen?
-- ---------------------------------------------------------------------
WITH cat AS (
    SELECT categoria,
           SUM(cantidad)                 AS unidades,
           SUM(ingreso_neto)             AS ingreso,
           SUM(margen_bruto)             AS margen,
           SUM(importe_reembolsado)      AS reembolsos,
           SUM(importe_vendido)          AS vendido,
           AVG(descuento_pct)            AS descuento_medio
    FROM vw_lineas
    GROUP BY categoria
)
SELECT categoria,
       unidades,
       ROUND(ingreso)                                       AS ingreso_eur,
       ROUND(100 * ingreso / SUM(ingreso) OVER (), 1)       AS peso_ingresos_pct,
       ROUND(margen)                                        AS margen_eur,
       ROUND(100 * margen / SUM(margen) OVER (), 1)         AS peso_margen_pct,
       ROUND(100 * margen / ingreso, 1)                     AS margen_pct,
       ROUND(100 * reembolsos / vendido, 1)                 AS pct_reembolsado,
       ROUND(descuento_medio, 1)                            AS descuento_medio_pct
FROM cat
ORDER BY margen DESC;

-- ---------------------------------------------------------------------
-- P5. Top 3 productos por margen dentro de cada categoría
-- ---------------------------------------------------------------------
WITH prod AS (
    SELECT categoria,
           producto,
           SUM(cantidad)     AS unidades,
           SUM(ingreso_neto) AS ingreso,
           SUM(margen_bruto) AS margen
    FROM vw_lineas
    GROUP BY categoria, producto
),
ranking AS (
    SELECT prod.*,
           DENSE_RANK() OVER (PARTITION BY categoria ORDER BY margen DESC) AS puesto
    FROM prod
)
SELECT categoria,
       puesto,
       producto,
       unidades,
       ROUND(ingreso)                   AS ingreso_eur,
       ROUND(margen)                    AS margen_eur,
       ROUND(100 * margen / ingreso, 1) AS margen_pct
FROM ranking
WHERE puesto <= 3
ORDER BY categoria, puesto;

-- ---------------------------------------------------------------------
-- P6. Productos que más ingresos generan pero menos margen dejan (tras devoluciones)
--     Candidatos a revisar precio, proveedor o política de devoluciones
-- ---------------------------------------------------------------------
WITH prod AS (
    SELECT producto,
           categoria,
           SUM(ingreso_neto)                                AS ingreso,
           SUM(margen_bruto)                                AS margen,
           SUM(unidades_devueltas) / SUM(cantidad)          AS tasa_devolucion
    FROM vw_lineas
    GROUP BY producto, categoria
    HAVING SUM(ingreso_neto) > 10000
)
SELECT producto,
       categoria,
       ROUND(ingreso)                       AS ingreso_eur,
       ROUND(margen)                        AS margen_eur,
       ROUND(100 * margen / ingreso, 1)     AS margen_pct,
       ROUND(100 * tasa_devolucion, 1)      AS devolucion_pct
FROM prod
ORDER BY margen / ingreso
LIMIT 10;

-- ---------------------------------------------------------------------
-- P7. Análisis ABC (Pareto) de productos por ingreso
--     A = hasta el 80 % acumulado, B = 80-95 %, C = resto
-- ---------------------------------------------------------------------
WITH prod AS (
    SELECT producto_id,
           producto,
           SUM(ingreso_neto) AS ingreso,
           SUM(margen_bruto) AS margen
    FROM vw_lineas
    GROUP BY producto_id, producto
),
acumulado AS (
    SELECT prod.*,
           SUM(ingreso) OVER (ORDER BY ingreso DESC, producto_id) / SUM(ingreso) OVER () AS pct_acumulado
    FROM prod
),
clasificado AS (
    SELECT acumulado.*,
           CASE
               WHEN pct_acumulado <= 0.80 THEN 'A'
               WHEN pct_acumulado <= 0.95 THEN 'B'
               ELSE 'C'
           END AS clase
    FROM acumulado
)
SELECT clase,
       COUNT(*)                                              AS productos,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)      AS pct_productos,
       ROUND(SUM(ingreso))                                   AS ingreso_eur,
       ROUND(100 * SUM(ingreso) / SUM(SUM(ingreso)) OVER (), 1) AS pct_ingresos,
       ROUND(100 * SUM(margen) / SUM(ingreso), 1)            AS margen_pct
FROM clasificado
GROUP BY clase
ORDER BY clase;

-- ---------------------------------------------------------------------
-- P8. Impacto de los descuentos en el margen
-- ---------------------------------------------------------------------
SELECT CASE
           WHEN descuento_pct = 0   THEN '0 % (sin descuento)'
           WHEN descuento_pct <= 10 THEN '1-10 %'
           WHEN descuento_pct <= 20 THEN '11-20 %'
           ELSE '> 20 %'
       END                                           AS tramo_descuento,
       COUNT(*)                                      AS lineas,
       ROUND(SUM(ingreso_neto))                      AS ingreso_eur,
       ROUND(100 * SUM(margen_bruto) / SUM(ingreso_neto), 1) AS margen_pct,
       ROUND(100 * SUM(CASE WHEN categoria = 'Electrónica' THEN margen_bruto END)
                 / SUM(CASE WHEN categoria = 'Electrónica' THEN ingreso_neto END), 1) AS margen_pct_electronica
FROM vw_lineas
GROUP BY tramo_descuento
ORDER BY MIN(descuento_pct);
