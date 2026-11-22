-- =====================================================================
-- 01_esquema.sql · Modelo relacional de la tienda online "NovaShop"
-- dialect: mysql 8.0+
-- Crea la base de datos, tablas, claves, restricciones e índices.
-- =====================================================================

SET NAMES utf8mb4;

DROP DATABASE IF EXISTS novashop;
CREATE DATABASE novashop CHARACTER SET utf8mb4 COLLATE utf8mb4_spanish_ci;
USE novashop;

-- ---------------------------------------------------------------------
-- Dimensiones
-- ---------------------------------------------------------------------
CREATE TABLE provincias (
    provincia_id   SMALLINT UNSIGNED PRIMARY KEY,
    provincia      VARCHAR(40)  NOT NULL UNIQUE,
    comunidad      VARCHAR(40)  NOT NULL,
    zona_envio     ENUM('Peninsula', 'Baleares', 'Canarias', 'Ceuta y Melilla') NOT NULL,
    plazo_prometido_dias TINYINT UNSIGNED NOT NULL COMMENT 'Plazo de entrega comunicado al cliente'
);

CREATE TABLE canales_adquisicion (
    canal_id  TINYINT UNSIGNED PRIMARY KEY,
    canal     VARCHAR(30) NOT NULL UNIQUE
);

CREATE TABLE categorias (
    categoria_id  TINYINT UNSIGNED PRIMARY KEY,
    categoria     VARCHAR(30) NOT NULL UNIQUE
);

CREATE TABLE productos (
    producto_id    SMALLINT UNSIGNED PRIMARY KEY,
    nombre         VARCHAR(80)   NOT NULL,
    categoria_id   TINYINT UNSIGNED NOT NULL,
    precio_lista   DECIMAL(10, 2) NOT NULL,
    coste_unitario DECIMAL(10, 2) NOT NULL,
    activo         BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT fk_productos_categoria FOREIGN KEY (categoria_id) REFERENCES categorias (categoria_id),
    CONSTRAINT chk_productos_precio CHECK (precio_lista > 0 AND coste_unitario > 0 AND coste_unitario < precio_lista)
);

CREATE TABLE clientes (
    cliente_id        INT UNSIGNED PRIMARY KEY,
    fecha_alta        DATE NOT NULL,
    anio_nacimiento   SMALLINT UNSIGNED NOT NULL,
    genero            ENUM('F', 'M', 'NS') NOT NULL COMMENT 'NS = no especificado',
    provincia_id      SMALLINT UNSIGNED NOT NULL,
    canal_id          TINYINT UNSIGNED NOT NULL COMMENT 'Canal por el que se captó al cliente',
    CONSTRAINT fk_clientes_provincia FOREIGN KEY (provincia_id) REFERENCES provincias (provincia_id),
    CONSTRAINT fk_clientes_canal FOREIGN KEY (canal_id) REFERENCES canales_adquisicion (canal_id),
    CONSTRAINT chk_clientes_nacimiento CHECK (anio_nacimiento BETWEEN 1930 AND 2010)
);

CREATE TABLE campanas (
    campana_id    SMALLINT UNSIGNED PRIMARY KEY,
    nombre        VARCHAR(60) NOT NULL,
    canal_id      TINYINT UNSIGNED NOT NULL,
    fecha_inicio  DATE NOT NULL,
    fecha_fin     DATE NOT NULL,
    descuento_pct DECIMAL(5, 2) NOT NULL,
    inversion     DECIMAL(12, 2) NOT NULL COMMENT 'Gasto en medios de la campaña (EUR)',
    CONSTRAINT fk_campanas_canal FOREIGN KEY (canal_id) REFERENCES canales_adquisicion (canal_id),
    CONSTRAINT chk_campanas_fechas CHECK (fecha_fin >= fecha_inicio),
    CONSTRAINT chk_campanas_descuento CHECK (descuento_pct BETWEEN 0 AND 60)
);

-- ---------------------------------------------------------------------
-- Hechos
-- ---------------------------------------------------------------------
CREATE TABLE pedidos (
    pedido_id      INT UNSIGNED PRIMARY KEY,
    cliente_id     INT UNSIGNED NOT NULL,
    fecha_pedido   DATETIME NOT NULL,
    dispositivo    ENUM('web', 'app') NOT NULL,
    metodo_pago    ENUM('tarjeta', 'paypal', 'bizum', 'contrareembolso', 'transferencia') NOT NULL,
    estado         ENUM('entregado', 'cancelado') NOT NULL,
    campana_id     SMALLINT UNSIGNED NULL,
    gastos_envio   DECIMAL(6, 2) NOT NULL DEFAULT 0,
    fecha_envio    DATE NULL,
    fecha_entrega  DATE NULL,
    CONSTRAINT fk_pedidos_cliente FOREIGN KEY (cliente_id) REFERENCES clientes (cliente_id),
    CONSTRAINT fk_pedidos_campana FOREIGN KEY (campana_id) REFERENCES campanas (campana_id),
    CONSTRAINT chk_pedidos_entrega CHECK (fecha_entrega IS NULL OR fecha_entrega >= fecha_envio)
);

CREATE TABLE lineas_pedido (
    pedido_id       INT UNSIGNED NOT NULL,
    linea           TINYINT UNSIGNED NOT NULL,
    producto_id     SMALLINT UNSIGNED NOT NULL,
    cantidad        SMALLINT UNSIGNED NOT NULL,
    precio_unitario DECIMAL(10, 2) NOT NULL COMMENT 'Precio de venta antes de descuento',
    descuento_pct   DECIMAL(5, 2) NOT NULL DEFAULT 0,
    PRIMARY KEY (pedido_id, linea),
    CONSTRAINT fk_lineas_pedido FOREIGN KEY (pedido_id) REFERENCES pedidos (pedido_id),
    CONSTRAINT fk_lineas_producto FOREIGN KEY (producto_id) REFERENCES productos (producto_id),
    CONSTRAINT chk_lineas_cantidad CHECK (cantidad > 0),
    CONSTRAINT chk_lineas_descuento CHECK (descuento_pct BETWEEN 0 AND 60)
);

CREATE TABLE devoluciones (
    devolucion_id       INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    pedido_id           INT UNSIGNED NOT NULL,
    linea               TINYINT UNSIGNED NOT NULL,
    fecha_devolucion    DATE NOT NULL,
    cantidad_devuelta   SMALLINT UNSIGNED NOT NULL,
    motivo              ENUM('talla/ajuste', 'defectuoso', 'no cumple expectativas', 'llegó tarde', 'error en pedido') NOT NULL,
    importe_reembolsado DECIMAL(10, 2) NOT NULL,
    CONSTRAINT fk_devoluciones_linea FOREIGN KEY (pedido_id, linea) REFERENCES lineas_pedido (pedido_id, linea),
    CONSTRAINT uq_devoluciones_linea UNIQUE (pedido_id, linea),
    CONSTRAINT chk_devoluciones_cantidad CHECK (cantidad_devuelta > 0)
);

-- Auditoría de cambios de precio (la rellena un trigger, ver 06_objetos_bd.sql)
CREATE TABLE historial_precios (
    historial_id    INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    producto_id     SMALLINT UNSIGNED NOT NULL,
    precio_anterior DECIMAL(10, 2) NOT NULL,
    precio_nuevo    DECIMAL(10, 2) NOT NULL,
    fecha_cambio    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    usuario         VARCHAR(80) NOT NULL,
    CONSTRAINT fk_historial_producto FOREIGN KEY (producto_id) REFERENCES productos (producto_id)
);

-- ---------------------------------------------------------------------
-- Índices para los patrones de consulta del análisis
-- (las FK ya crean índice sobre su columna en InnoDB)
-- ---------------------------------------------------------------------
CREATE INDEX ix_pedidos_fecha          ON pedidos (fecha_pedido);
CREATE INDEX ix_pedidos_cliente_fecha  ON pedidos (cliente_id, fecha_pedido);
CREATE INDEX ix_pedidos_estado_fecha   ON pedidos (estado, fecha_pedido);
CREATE INDEX ix_clientes_alta          ON clientes (fecha_alta);
