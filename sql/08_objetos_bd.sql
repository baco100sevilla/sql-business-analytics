-- =====================================================================
-- 08_objetos_bd.sql · Procedimientos, funciones y triggers
-- dialect: mysql 8.0+
-- Ejecutar desde MySQL Workbench o la consola `mysql` (usa DELIMITER).
-- =====================================================================
SET NAMES utf8mb4;
USE novashop;

DROP FUNCTION  IF EXISTS fn_margen_pct;
DROP PROCEDURE IF EXISTS sp_informe_periodo;
DROP PROCEDURE IF EXISTS sp_ficha_cliente;
DROP TRIGGER   IF EXISTS trg_productos_cambio_precio;

DELIMITER $$

-- ---------------------------------------------------------------------
-- Función: margen en % protegido contra división por cero
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_margen_pct(p_margen DECIMAL(14, 2), p_ingreso DECIMAL(14, 2))
RETURNS DECIMAL(6, 1)
DETERMINISTIC
NO SQL
BEGIN
    IF p_ingreso IS NULL OR p_ingreso = 0 THEN
        RETURN NULL;
    END IF;
    RETURN ROUND(100 * p_margen / p_ingreso, 1);
END$$

-- ---------------------------------------------------------------------
-- Procedimiento: informe de KPIs para cualquier periodo, comparado con el mismo periodo del año anterior
-- Uso: CALL sp_informe_periodo('2025-11-01', '2025-11-30');
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_informe_periodo(IN p_inicio DATE, IN p_fin DATE)
BEGIN
    IF p_fin < p_inicio THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La fecha de fin debe ser posterior a la de inicio';
    END IF;

    -- 1) KPIs del periodo frente al año anterior
    WITH periodos AS (
        SELECT 'Actual' AS periodo, p_inicio AS ini, p_fin AS fin
        UNION ALL
        SELECT 'Año anterior', DATE_SUB(p_inicio, INTERVAL 1 YEAR), DATE_SUB(p_fin, INTERVAL 1 YEAR)
    )
    SELECT pe.periodo,
           pe.ini                                   AS desde,
           pe.fin                                   AS hasta,
           COUNT(p.pedido_id)                       AS pedidos,
           COUNT(DISTINCT p.cliente_id)             AS clientes,
           ROUND(SUM(p.ingreso_neto))               AS ingreso_neto_eur,
           fn_margen_pct(SUM(p.margen_bruto), SUM(p.ingreso_neto)) AS margen_pct,
           ROUND(AVG(p.importe_vendido), 2)         AS ticket_medio_eur
    FROM periodos pe
    LEFT JOIN vw_pedidos p
           ON DATE(p.fecha_pedido) BETWEEN pe.ini AND pe.fin
    GROUP BY pe.periodo, pe.ini, pe.fin
    ORDER BY pe.ini DESC;

    -- 2) Desglose por categoría en el periodo actual
    SELECT categoria,
           ROUND(SUM(ingreso_neto))                          AS ingreso_neto_eur,
           fn_margen_pct(SUM(margen_bruto), SUM(ingreso_neto)) AS margen_pct
    FROM vw_lineas
    WHERE fecha BETWEEN p_inicio AND p_fin
    GROUP BY categoria
    ORDER BY ingreso_neto_eur DESC;
END$$

-- ---------------------------------------------------------------------
-- Procedimiento: ficha 360º de un cliente
-- Uso: CALL sp_ficha_cliente(257);
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_ficha_cliente(IN p_cliente_id INT UNSIGNED)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM clientes WHERE cliente_id = p_cliente_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cliente no encontrado';
    END IF;

    SELECT c.cliente_id,
           c.fecha_alta,
           pv.provincia,
           ca.canal                                       AS canal_captacion,
           COUNT(p.pedido_id)                             AS pedidos,
           ROUND(COALESCE(SUM(p.ingreso_neto), 0), 2)     AS ingreso_total_eur,
           MIN(p.fecha_pedido)                            AS primera_compra,
           MAX(p.fecha_pedido)                            AS ultima_compra,
           ROUND(100 * AVG(p.con_devolucion), 1)          AS pct_pedidos_con_devolucion
    FROM clientes c
    JOIN provincias pv          ON pv.provincia_id = c.provincia_id
    JOIN canales_adquisicion ca ON ca.canal_id = c.canal_id
    LEFT JOIN vw_pedidos p      ON p.cliente_id = c.cliente_id
    WHERE c.cliente_id = p_cliente_id
    GROUP BY c.cliente_id, c.fecha_alta, pv.provincia, ca.canal;

    SELECT categoria,
           SUM(cantidad)              AS unidades,
           ROUND(SUM(ingreso_neto), 2) AS ingreso_eur
    FROM vw_lineas
    WHERE cliente_id = p_cliente_id
    GROUP BY categoria
    ORDER BY ingreso_eur DESC;
END$$

-- ---------------------------------------------------------------------
-- Trigger: auditoría automática de cambios de precio
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_productos_cambio_precio
AFTER UPDATE ON productos
FOR EACH ROW
BEGIN
    IF NEW.precio_lista <> OLD.precio_lista THEN
        INSERT INTO historial_precios (producto_id, precio_anterior, precio_nuevo, usuario)
        VALUES (NEW.producto_id, OLD.precio_lista, NEW.precio_lista, CURRENT_USER());
    END IF;
END$$

DELIMITER ;

-- ---------------------------------------------------------------------
-- Demostración
-- ---------------------------------------------------------------------
CALL sp_informe_periodo('2025-11-01', '2025-11-30');
CALL sp_ficha_cliente(257);

-- El trigger registra el cambio; se hace dentro de una transacción y se deshace para no alterar los datos
START TRANSACTION;
UPDATE productos SET precio_lista = precio_lista * 1.05 WHERE producto_id IN (1, 2);
SELECT * FROM historial_precios;
ROLLBACK;
