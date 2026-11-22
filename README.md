# SQL Business Analytics — Ventas y Rentabilidad

**MySQL · SQL avanzado · Python · pandas · GitHub**

Análisis de ventas y rentabilidad de una tienda online sobre una base de datos relacional en MySQL: ingresos, márgenes, clientes y rentabilidad por producto, con controles de calidad, optimización y documentación reproducible.

> *NovaShop* es una tienda online ficticia. Los datos son **sintéticos**: los genera un script de Python con semilla fija, con patrones de negocio realistas y errores de datos introducidos a propósito para los controles de calidad.

## Resumen

| | 2023 | 2024 | 2025 |
|---|---:|---:|---:|
| Ingreso neto | 522.674 € | 1.176.751 € | **1.650.986 €** |
| Crecimiento | — | +125 % | +40 % |
| Margen bruto | 28,7 % | 31,2 % | 33,0 % |
| Pedidos | 3.501 | 7.741 | 10.615 |

**Hallazgos principales**

1. **Electrónica genera el 41 % de los ingresos, pero solo el 25 % del margen.** Con descuentos de más del 20 % vende a pérdida (margen del −3 %).
2. **Black Friday es la campaña que más vende (138 k€), pero tiene un ROI del −12 %** por su descuento del 25 %. Navidad, con un 10 %, alcanza un ROI del +79 %.
3. **Los clientes de referidos y email valen casi el doble** que los de afiliados y redes sociales (172 € frente a 91 € de margen en 12 meses).
4. **Llegar tarde cuesta dinero:** en Moda, las devoluciones pasan del 17 % al 37 % con retraso, y Madrid incumple el plazo en el 64 % de los pedidos de 2025 porque promete 3 días en vez de 4.
5. **El 20 % de los clientes genera el 61 % de los ingresos.** El segmento "En riesgo" (24 % de los ingresos) lleva 590 días de media sin comprar.

## Modelo de datos

```mermaid
erDiagram
    provincias ||--o{ clientes : "reside en"
    canales_adquisicion ||--o{ clientes : "capta"
    canales_adquisicion ||--o{ campanas : "difunde"
    clientes ||--o{ pedidos : "realiza"
    campanas |o--o{ pedidos : "atribuye"
    pedidos ||--|{ lineas_pedido : "contiene"
    categorias ||--o{ productos : "agrupa"
    productos ||--o{ lineas_pedido : "se vende en"
    lineas_pedido ||--o| devoluciones : "puede tener"
    productos ||--o{ historial_precios : "audita"
```

9.000 clientes · 22.562 pedidos · 37.554 líneas · 3.614 devoluciones · 120 productos · 2023-2025. Claves primarias y foráneas, restricciones `CHECK`, `ENUM` e índices diseñados para las consultas del análisis.

## Técnicas utilizadas

- **SQL avanzado:** CTE (incluida una recursiva), funciones de ventana (`LAG`, `LEAD`, `ROW_NUMBER`, `DENSE_RANK`, `NTILE`, `SUM/AVG OVER` con marcos), pivotes con agregación condicional.
- **Análisis:** KPIs y crecimiento, estacionalidad, Pareto ABC, segmentación RFM, cohortes de retención, LTV por canal, análisis de cesta (*lift*), ROI de campañas.
- **Base de datos:** vistas como capa de reglas de negocio, procedimientos almacenados, función, trigger de auditoría y transacciones.
- **Rendimiento:** `EXPLAIN ANALYZE`, índices compuestos, consultas *sargables* y tabla pre-agregada.
- **Python:** conciliación SQL–pandas, gráficos con Matplotlib y 7 pruebas con pytest.

## Resultados

![Ingresos mensuales](images/01_ingresos_mensuales.png)

![Ingresos vs margen por categoría](images/02_ingresos_vs_margen_categoria.png)

![Descuento vs margen](images/03_descuento_vs_margen.png)

![Cohortes de retención](images/04_cohortes_retencion.png)

![ROI de campañas](images/05_roi_campanas.png)

**Segmentación RFM** ejecutada en VS Code con SQLTools:

![Consulta de segmentación RFM y su resultado](images/07_consulta_rfm.png)

## Recomendaciones

1. Limitar los descuentos de Electrónica al 10 %.
2. Rediseñar Black Friday: concentrar los descuentos en categorías de alto margen (Moda, Belleza).
3. Pasar el presupuesto de influencers (ROI del −81 %) a email y a un programa de referidos.
4. Revisar los plazos de entrega en Madrid y en las islas.
5. Guía de tallas en Moda (el 65 % de sus devoluciones son por talla).
6. Campaña de reactivación para el segmento "En riesgo".

## Calidad de datos y fiabilidad

Antes de analizar se ejecutan 10 controles (`sql/03_calidad_datos.sql`):

![Controles de calidad ejecutados en VS Code](images/06_consulta_calidad.png)

| Control | Resultado | Tratamiento |
|---|---:|---|
| Integridad (fechas imposibles, pedidos sin líneas, devoluciones incoherentes…) | 0 | — |
| Pedidos duplicados por "doble clic" | 14 | Se excluyen en las vistas |
| Precios mal cargados (falta un dígito) | 9 | Se mantienen (es lo que se cobró) y se marcan |
| Clientes registrados sin compras | 1.078 | Se analizan aparte |

- **Conciliación:** `python/analisis.py` recalcula ingresos y margen en pandas desde las tablas originales y cuadra con el SQL al céntimo. Durante la conciliación se detectó y corrigió una diferencia de redondeo entre MySQL (los ,5 hacia arriba) y NumPy (redondeo bancario).
- **Pruebas:** 7 tests con pytest.

## Optimización

| Caso | Antes | Después |
|---|---|---|
| Filtro con `YEAR()` frente a rango sobre la columna | ~21.900 filas evaluadas | ~1.300 filas (*index range scan*) |
| Historial de un cliente con índice `(cliente_id, fecha_pedido)` | 4,6 ms (*table scan*) | 0,06 ms |
| Informe mensual desde la vista frente a la tabla agregada | 302 ms | 5 ms |

## Estructura

```
sql/         01-09: esquema, datos, calidad, vistas, análisis, objetos de BD y optimización
             mis_consultas.sql: ejercicios de práctica tipo entrevista
python/      generar_datos.py (datos sintéticos) · analisis.py (conciliación y gráficos)
tests/       pruebas con pytest
docs/        diccionario de métricas y reglas de limpieza
images/      gráficos y capturas
resultados/  CSV para Power BI o Excel
```

## Cómo ejecutarlo

1. **Base de datos (MySQL 8.0):** ejecuta en orden los scripts de `sql/`, desde la consola con `SOURCE ruta/sql/01_esquema.sql` o desde MySQL Workbench.
2. **Python 3.11+** (PowerShell):

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
$env:MYSQL_URL = "mysql+pymysql://usuario:contraseña@localhost:3306/novashop?charset=utf8mb4"
python python\analisis.py
pytest -q
```

Se recomienda un usuario de MySQL de solo lectura para Python.

## Mejoras tras la revisión

- Corregido un comentario que no coincidía con el código en el control de precios anómalos.
- Código actualizado para pandas 3 (`join` con sufijos obsoleto, sustituido por `merge`).
- Corregido el número de pedidos cancelados en el diccionario de métricas.

## Limitaciones

- Datos sintéticos: ilustran el método, no una empresa real.
- La atribución de campañas es por código de descuento y no mide ventas incrementales.
- El margen es bruto de producto: no incluye logística ni marketing.

## Autor

**Antonio Javier Ruiz Baco** · Junior Data Analyst | BI Analyst  
[LinkedIn](https://www.linkedin.com/in/antoniojavierruizbaco) · [OLIVAR 360°](https://github.com/baco100sevilla/OLIVAR-360)
