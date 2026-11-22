-- =====================================================================
-- 04_vistas.sql · Capa de análisis (vistas reutilizables)
-- dialect: mysql 8.0+
--
-- Reglas de negocio aplicadas (ver docs/diccionario_metricas.md):
--   * Se excluyen los pedidos cancelados y las copias de pedidos duplicados.
--   * Las líneas con precio anómalo se MANTIENEN (es lo que se cobró) y se marcan.
--   * Ingreso neto = importe tras descuento - importe reembolsado.
--   * Coste = coste unitario x unidades no devueltas (lo devuelto vuelve al stock).
--   * Margen bruto = ingreso neto - coste. Los gastos de envío no entran en el margen de producto.
-- =====================================================================
SET NAMES utf8mb4;
USE novashop;

-- ---------------------------------------------------------------------
-- Pedidos válidos: entregados y sin duplicados
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_pedidos_validos AS
WITH importes AS (
    SELECT pedido_id,
           SUM(cantidad * precio_unitario) AS importe
    FROM lineas_pedido
    GROUP BY pedido_id
),
numerados AS (
    SELECT p.*,
           ROW_NUMBER() OVER (
               PARTITION BY p.cliente_id, p.fecha_pedido, i.importe
               ORDER BY p.pedido_id
           ) AS rn
    FROM pedidos p
    JOIN importes i ON i.pedido_id = p.pedido_id
)
SELECT pedido_id,
       cliente_id,
       fecha_pedido,
       dispositivo,
       metodo_pago,
       campana_id,
       gastos_envio,
       fecha_envio,
       fecha_entrega
FROM numerados
WHERE rn = 1
  AND estado = 'entregado';

-- ---------------------------------------------------------------------
-- Líneas enriquecidas: una fila por línea de pedido válida
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_lineas AS
SELECT
    lp.pedido_id,
    lp.linea,
    p.cliente_id,
    p.fecha_pedido,
    DATE(p.fecha_pedido)                                           AS fecha,
    DATE_FORMAT(p.fecha_pedido, '%Y-%m-01')                        AS mes,
    p.campana_id,
    pr.producto_id,
    pr.nombre                                                      AS producto,
    c.categoria,
    lp.cantidad,
    lp.precio_unitario,
    lp.descuento_pct,
    COALESCE(d.cantidad_devuelta, 0)                               AS unidades_devueltas,
    ROUND(lp.cantidad * lp.precio_unitario * (1 - lp.descuento_pct / 100), 2)        AS importe_vendido,
    COALESCE(d.importe_reembolsado, 0)                             AS importe_reembolsado,
    ROUND(lp.cantidad * lp.precio_unitario * (1 - lp.descuento_pct / 100)
          - COALESCE(d.importe_reembolsado, 0), 2)                 AS ingreso_neto,
    ROUND(pr.coste_unitario * (lp.cantidad - COALESCE(d.cantidad_devuelta, 0)), 2)   AS coste,
    ROUND(lp.cantidad * lp.precio_unitario * (1 - lp.descuento_pct / 100)
          - COALESCE(d.importe_reembolsado, 0)
          - pr.coste_unitario * (lp.cantidad - COALESCE(d.cantidad_devuelta, 0)), 2) AS margen_bruto,
    (lp.precio_unitario < 0.5 * pr.precio_lista)                   AS precio_anomalo
FROM lineas_pedido lp
JOIN vw_pedidos_validos p ON p.pedido_id = lp.pedido_id
JOIN productos pr         ON pr.producto_id = lp.producto_id
JOIN categorias c         ON c.categoria_id = pr.categoria_id
LEFT JOIN devoluciones d  ON d.pedido_id = lp.pedido_id AND d.linea = lp.linea;

-- ---------------------------------------------------------------------
-- Resumen por pedido (incluye logística)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_pedidos AS
SELECT
    p.pedido_id,
    p.cliente_id,
    p.fecha_pedido,
    DATE_FORMAT(p.fecha_pedido, '%Y-%m-01')                         AS mes,
    p.dispositivo,
    p.metodo_pago,
    p.campana_id,
    p.gastos_envio,
    SUM(l.cantidad)                                                AS unidades,
    COUNT(*)                                                       AS lineas,
    SUM(l.importe_vendido)                                         AS importe_vendido,
    SUM(l.ingreso_neto)                                            AS ingreso_neto,
    SUM(l.margen_bruto)                                            AS margen_bruto,
    MAX(l.unidades_devueltas > 0)                                  AS con_devolucion,
    DATEDIFF(p.fecha_entrega, DATE(p.fecha_pedido))                AS dias_entrega,
    (DATEDIFF(p.fecha_entrega, DATE(p.fecha_pedido)) > pv.plazo_prometido_dias) AS entrega_tarde,
    pv.zona_envio,
    pv.comunidad
FROM vw_pedidos_validos p
JOIN vw_lineas l    ON l.pedido_id = p.pedido_id
JOIN clientes c     ON c.cliente_id = p.cliente_id
JOIN provincias pv  ON pv.provincia_id = c.provincia_id
GROUP BY p.pedido_id, p.cliente_id, p.fecha_pedido, p.dispositivo, p.metodo_pago, p.campana_id,
         p.gastos_envio, p.fecha_entrega, pv.plazo_prometido_dias, pv.zona_envio, pv.comunidad;
