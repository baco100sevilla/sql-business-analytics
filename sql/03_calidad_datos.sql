-- =====================================================================
-- 03_calidad_datos.sql · Controles de calidad antes de analizar
-- dialect: mysql 8.0+
-- Cada control devuelve: nombre, nº de registros afectados y resultado.
-- Un control "REVISAR" no rompe nada: se documenta y se trata en las vistas (04_vistas.sql).
-- =====================================================================
SET NAMES utf8mb4;
USE novashop;

-- ---------------------------------------------------------------------
-- 1. Resumen de controles
-- ---------------------------------------------------------------------
WITH controles AS (
    -- Integridad: pedidos sin líneas
    SELECT 'Pedidos sin líneas' AS control,
           COUNT(*) AS afectados
    FROM pedidos p
    WHERE NOT EXISTS (SELECT 1 FROM lineas_pedido lp WHERE lp.pedido_id = p.pedido_id)

    UNION ALL
    -- Coherencia de estados: cancelados con fechas de envío
    SELECT 'Cancelados con fecha de envío o entrega',
           COUNT(*)
    FROM pedidos
    WHERE estado = 'cancelado'
      AND (fecha_envio IS NOT NULL OR fecha_entrega IS NOT NULL)

    UNION ALL
    -- Coherencia de estados: entregados sin fecha de entrega
    SELECT 'Entregados sin fecha de entrega',
           COUNT(*)
    FROM pedidos
    WHERE estado = 'entregado'
      AND fecha_entrega IS NULL

    UNION ALL
    -- Fechas imposibles: envío anterior al pedido
    SELECT 'Envío anterior a la fecha de pedido',
           COUNT(*)
    FROM pedidos
    WHERE fecha_envio < DATE(fecha_pedido)

    UNION ALL
    -- Pedidos anteriores al alta del cliente
    SELECT 'Pedidos anteriores al alta del cliente',
           COUNT(*)
    FROM pedidos p
    JOIN clientes c ON c.cliente_id = p.cliente_id
    WHERE DATE(p.fecha_pedido) < c.fecha_alta

    UNION ALL
    -- Devoluciones de pedidos cancelados o que superan lo comprado
    SELECT 'Devoluciones incoherentes (pedido cancelado o más unidades de las compradas)',
           COUNT(*)
    FROM devoluciones d
    JOIN lineas_pedido lp ON lp.pedido_id = d.pedido_id AND lp.linea = d.linea
    JOIN pedidos p        ON p.pedido_id = d.pedido_id
    WHERE p.estado = 'cancelado'
       OR d.cantidad_devuelta > lp.cantidad

    UNION ALL
    -- Duplicados: mismo cliente, mismo instante y mismo importe (doble clic)
    SELECT 'Pedidos duplicados (copias sobrantes)',
           COUNT(*)
    FROM (
        SELECT p.pedido_id,
               ROW_NUMBER() OVER (
                   PARTITION BY p.cliente_id, p.fecha_pedido, t.importe
                   ORDER BY p.pedido_id
               ) AS rn
        FROM pedidos p
        JOIN (
            SELECT pedido_id,
                   SUM(cantidad * precio_unitario) AS importe
            FROM lineas_pedido
            GROUP BY pedido_id
        ) AS t ON t.pedido_id = p.pedido_id
    ) AS d
    WHERE d.rn > 1

    UNION ALL
    -- Precios anómalos: precio de venta < 50 % del precio de lista (umbral amplio: absorbe la
    -- inflación de precios de 2023-2025, que es < 10 %, y detecta errores como un dígito de menos)
    SELECT 'Líneas con precio anómalo (< 50 % del precio de lista)',
           COUNT(*)
    FROM lineas_pedido lp
    JOIN productos pr ON pr.producto_id = lp.producto_id
    WHERE lp.precio_unitario < 0.5 * pr.precio_lista

    UNION ALL
    -- Reembolsos mayores que el importe pagado por la línea
    SELECT 'Reembolsos superiores al importe pagado',
           COUNT(*)
    FROM devoluciones d
    JOIN lineas_pedido lp ON lp.pedido_id = d.pedido_id AND lp.linea = d.linea
    WHERE d.importe_reembolsado > lp.cantidad * lp.precio_unitario * (1 - lp.descuento_pct / 100) + 0.01

    UNION ALL
    -- Clientes registrados que nunca han comprado (no es un error, pero conviene cuantificarlo)
    SELECT 'Clientes sin ningún pedido (informativo)',
           COUNT(*)
    FROM clientes c
    WHERE NOT EXISTS (SELECT 1 FROM pedidos p WHERE p.cliente_id = c.cliente_id)
)
SELECT control,
       afectados,
       CASE
           WHEN control LIKE '%informativo%' THEN 'INFO'
           WHEN afectados = 0               THEN 'OK'
           ELSE 'REVISAR'
       END AS resultado
FROM controles;

-- ---------------------------------------------------------------------
-- 2. Detalle de los problemas encontrados
-- ---------------------------------------------------------------------
-- 2a. Pedidos duplicados: original y copia, lado a lado
WITH importes AS (
    SELECT pedido_id,
           SUM(cantidad * precio_unitario) AS importe
    FROM lineas_pedido
    GROUP BY pedido_id
),
marcados AS (
    SELECT p.pedido_id,
           p.cliente_id,
           p.fecha_pedido,
           i.importe,
           FIRST_VALUE(p.pedido_id) OVER w AS pedido_original,
           ROW_NUMBER()             OVER w AS rn
    FROM pedidos p
    JOIN importes i ON i.pedido_id = p.pedido_id
    WINDOW w AS (PARTITION BY p.cliente_id, p.fecha_pedido, i.importe ORDER BY p.pedido_id)
)
SELECT pedido_original,
       pedido_id AS pedido_duplicado,
       cliente_id,
       fecha_pedido,
       importe
FROM marcados
WHERE rn > 1
ORDER BY fecha_pedido;

-- 2b. Líneas con precio anómalo
SELECT lp.pedido_id,
       lp.linea,
       pr.nombre,
       pr.precio_lista,
       lp.precio_unitario,
       ROUND(lp.precio_unitario / pr.precio_lista * 100, 1) AS pct_sobre_lista
FROM lineas_pedido lp
JOIN productos pr ON pr.producto_id = lp.producto_id
WHERE lp.precio_unitario < 0.5 * pr.precio_lista
ORDER BY pct_sobre_lista;

-- 2c. Perfil de nulos en columnas opcionales (esperados solo en pedidos cancelados / sin campaña)
SELECT estado,
       COUNT(*)                                    AS pedidos,
       SUM(fecha_envio IS NULL)                    AS sin_fecha_envio,
       SUM(fecha_entrega IS NULL)                  AS sin_fecha_entrega,
       ROUND(100 * AVG(campana_id IS NULL), 1)     AS pct_sin_campana
FROM pedidos
GROUP BY estado;
