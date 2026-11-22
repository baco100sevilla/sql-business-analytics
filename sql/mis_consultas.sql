-- =====================================================================
-- mis_consultas.sql · Ejercicios de práctica (tipo entrevista técnica)
-- dialect: mysql 8.0+
-- =====================================================================
USE novashop;

-- ---------------------------------------------------------------------
-- Ejercicio 1 · Cumplimiento de plazos de entrega por comunidad (2025)
-- ---------------------------------------------------------------------
-- Claves de la solución:
--   * El plazo prometido está en provincias -> pedidos JOIN clientes JOIN provincias.
--   * fecha_pedido es DATETIME y fecha_entrega es DATE -> DATE(fecha_pedido) para contar días naturales.
--   * En MySQL una comparación vale 1 o 0: SUM(condición) cuenta y AVG(condición) da la proporción.
--   * Filtro de fechas por rango (sargable) -> usa el índice ix_pedidos_estado_fecha (estado, fecha_pedido).
--   * HAVING filtra grupos (comunidades con >= 100 pedidos); WHERE filtra filas.
SELECT
    pv.comunidad,
    COUNT(*)                                                               AS pedidos_entregados,
    ROUND(AVG(DATEDIFF(p.fecha_entrega, DATE(p.fecha_pedido))), 1)         AS dias_medios_entrega,
    SUM(DATEDIFF(p.fecha_entrega, DATE(p.fecha_pedido)) > pv.plazo_prometido_dias)              AS pedidos_con_retraso,
    ROUND(100 * AVG(DATEDIFF(p.fecha_entrega, DATE(p.fecha_pedido)) > pv.plazo_prometido_dias), 1) AS pct_retraso
FROM pedidos p
JOIN clientes c    ON c.cliente_id = p.cliente_id
JOIN provincias pv ON pv.provincia_id = c.provincia_id
WHERE p.estado = 'entregado'
  AND p.fecha_pedido >= '2025-01-01'
  AND p.fecha_pedido <  '2026-01-01'
GROUP BY pv.comunidad
HAVING COUNT(*) >= 100
ORDER BY pct_retraso DESC;

-- Resultado (extracto): Comunidad de Madrid 1.169 pedidos, 3,1 días, 63,7 % con retraso ·
-- Canarias 38,9 % · Illes Balears 38,4 % · ... · Aragón 8,7 %.
--
-- HALLAZGO: Madrid tarda lo mismo que el resto de la Península (3,1 días), pero promete
-- entregar en 3 días en vez de 4. Por eso incumple casi 2 de cada 3 pedidos. En el total
-- peninsular (19 %) este problema quedaba oculto: solo aparece al desglosar.
-- Recomendación: prometer 4 días en Madrid o mejorar su logística.
--
-- a) ¿Por qué el filtro de 2025 así? Porque un rango sobre la columna (>= 1 ene y < 1 ene del
--    año siguiente) es "sargable": MySQL usa el índice (estado, fecha_pedido) con un index range
--    scan. Con YEAR(fecha_pedido) = 2025 tendría que calcular la función fila a fila y no podría
--    usar la parte de la fecha del índice. El "< 2026-01-01" incluye todo el 31/12 aunque tenga hora.
--
-- b) ¿Afectan los duplicados? Sí, un poco: 4 de las 14 copias duplicadas son pedidos entregados
--    de 2025 (Castilla-La Mancha, Andalucía, Cataluña y Extremadura cuentan 1 pedido de más).
--    Lo correcto es usar la vista vw_pedidos_validos, que ya los excluye (versión de abajo).
--    Contrapartida: la vista calcula una función de ventana sobre toda la tabla, así que el
--    filtro de fechas no aprovecha el índice. Con más datos, convendría excluir los duplicados
--    en una tabla limpia o materializada.

-- Versión "analista senior": CTE + CASE WHEN (legible y portable a BigQuery, SQL Server o
-- PostgreSQL) sobre pedidos válidos (vw_pedidos_validos: sin cancelados ni duplicados).
-- Diferencia con la versión directa: 4 pedidos duplicados menos (Castilla-La Mancha 432,
-- Andalucía 1.962, Cataluña 1.974 y Extremadura 243 pedidos).
WITH entregas AS (
    SELECT pv.comunidad,
           DATEDIFF(p.fecha_entrega, DATE(p.fecha_pedido)) AS dias_entrega,
           pv.plazo_prometido_dias
    FROM vw_pedidos_validos p          -- la vista ya filtra estado = 'entregado'
    JOIN clientes c    ON c.cliente_id = p.cliente_id
    JOIN provincias pv ON pv.provincia_id = c.provincia_id
    WHERE p.fecha_pedido >= '2025-01-01'
      AND p.fecha_pedido <  '2026-01-01'
)
SELECT comunidad,
       COUNT(*)                                                               AS pedidos_entregados,
       ROUND(AVG(dias_entrega), 1)                                            AS dias_medios_entrega,
       SUM(CASE WHEN dias_entrega > plazo_prometido_dias THEN 1 ELSE 0 END)   AS pedidos_con_retraso,
       ROUND(100 * SUM(CASE WHEN dias_entrega > plazo_prometido_dias THEN 1 ELSE 0 END)
                 / COUNT(*), 1)                                               AS pct_retraso
FROM entregas
GROUP BY comunidad
HAVING COUNT(*) >= 100
ORDER BY pct_retraso DESC;
