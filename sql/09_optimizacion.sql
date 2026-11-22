-- =====================================================================
-- 09_optimizacion.sql · Rendimiento: índices, consultas "sargables" y tablas agregadas
-- dialect: mysql 8.0.18+ (EXPLAIN ANALYZE)
-- Compara planes de ejecución ANTES y DESPUÉS de cada mejora.
-- En EXPLAIN ANALYZE fíjate en: tipo de acceso (table scan vs index range) y "actual time".
-- =====================================================================
SET NAMES utf8mb4;
USE novashop;

-- ---------------------------------------------------------------------
-- 1. Consultas sargables: no aplicar funciones sobre la columna filtrada
-- ---------------------------------------------------------------------
-- MAL: con YEAR()/MONTH() sobre la columna, MySQL solo puede usar la parte "estado" del índice
--      (estado, fecha_pedido) y evalúa la fecha fila a fila en TODOS los pedidos entregados (~21.900)
EXPLAIN ANALYZE
SELECT COUNT(*), SUM(gastos_envio)
FROM pedidos
WHERE estado = 'entregado'
  AND YEAR(fecha_pedido) = 2025
  AND MONTH(fecha_pedido) = 11;

-- BIEN: rango sobre la columna -> "index range scan" que lee solo los pedidos de noviembre (~1.300)
EXPLAIN ANALYZE
SELECT COUNT(*), SUM(gastos_envio)
FROM pedidos
WHERE estado = 'entregado'
  AND fecha_pedido >= '2025-11-01'
  AND fecha_pedido <  '2025-12-01';

-- ---------------------------------------------------------------------
-- 2. Efecto de un índice compuesto (cliente_id, fecha_pedido)
--    Consulta típica: historial de compras de un cliente ordenado por fecha
-- ---------------------------------------------------------------------
ALTER TABLE pedidos DROP FOREIGN KEY fk_pedidos_cliente;   -- la FK necesita un índice: la quitamos temporalmente
DROP INDEX ix_pedidos_cliente_fecha ON pedidos;

EXPLAIN ANALYZE
SELECT pedido_id, fecha_pedido, estado
FROM pedidos
WHERE cliente_id = 257
ORDER BY fecha_pedido DESC;

CREATE INDEX ix_pedidos_cliente_fecha ON pedidos (cliente_id, fecha_pedido);
ALTER TABLE pedidos ADD CONSTRAINT fk_pedidos_cliente FOREIGN KEY (cliente_id) REFERENCES clientes (cliente_id);

EXPLAIN ANALYZE
SELECT pedido_id, fecha_pedido, estado
FROM pedidos
WHERE cliente_id = 257
ORDER BY fecha_pedido DESC;

-- ---------------------------------------------------------------------
-- 3. Tabla agregada para cuadros de mando (Power BI, informes recurrentes)
--    Las vistas se recalculan en cada consulta; una tabla diaria pre-agregada
--    responde en milisegundos y se refresca con un procedimiento.
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS agg_ventas_diarias;
CREATE TABLE agg_ventas_diarias (
    fecha             DATE         NOT NULL,
    categoria         VARCHAR(30)  NOT NULL,
    lineas            INT UNSIGNED NOT NULL,
    unidades          INT UNSIGNED NOT NULL,
    ingreso_neto      DECIMAL(14, 2) NOT NULL,
    margen_bruto      DECIMAL(14, 2) NOT NULL,
    importe_reembolsado DECIMAL(14, 2) NOT NULL,
    actualizado_en    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (fecha, categoria)
);

DROP PROCEDURE IF EXISTS sp_refrescar_agregados;
DELIMITER $$
CREATE PROCEDURE sp_refrescar_agregados()
BEGIN
    START TRANSACTION;
    DELETE FROM agg_ventas_diarias;
    INSERT INTO agg_ventas_diarias (fecha, categoria, lineas, unidades, ingreso_neto, margen_bruto, importe_reembolsado)
    SELECT fecha,
           categoria,
           COUNT(*),
           SUM(cantidad),
           SUM(ingreso_neto),
           SUM(margen_bruto),
           SUM(importe_reembolsado)
    FROM vw_lineas
    GROUP BY fecha, categoria;
    COMMIT;
END$$
DELIMITER ;

CALL sp_refrescar_agregados();

-- ANTES: ingresos y margen mensuales por categoría desde la vista
EXPLAIN ANALYZE
SELECT DATE_FORMAT(fecha, '%Y-%m') AS mes, categoria, SUM(ingreso_neto), SUM(margen_bruto)
FROM vw_lineas
GROUP BY DATE_FORMAT(fecha, '%Y-%m'), categoria;

-- DESPUÉS: la misma consulta desde la tabla agregada
EXPLAIN ANALYZE
SELECT DATE_FORMAT(fecha, '%Y-%m') AS mes, categoria, SUM(ingreso_neto), SUM(margen_bruto)
FROM agg_ventas_diarias
GROUP BY DATE_FORMAT(fecha, '%Y-%m'), categoria;

-- Comprobación: ambas fuentes deben dar el mismo total
SELECT (SELECT ROUND(SUM(ingreso_neto), 2) FROM vw_lineas)          AS total_vista,
       (SELECT ROUND(SUM(ingreso_neto), 2) FROM agg_ventas_diarias) AS total_agregado;
