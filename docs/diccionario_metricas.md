# Diccionario de métricas y reglas de negocio

Todas las métricas se calculan sobre las vistas de `sql/04_vistas.sql`, para que cualquier consulta use la misma definición.

## Reglas de limpieza

| Regla | Motivo | Impacto |
|---|---|---|
| Se excluyen los pedidos **cancelados** | No generan ingreso ni coste | 691 pedidos |
| Se excluyen las **copias de pedidos duplicados** (mismo cliente, mismo instante, mismo importe) | Error de "doble clic"; se conserva el pedido con menor `pedido_id` | 14 pedidos |
| Las líneas con **precio anómalo** (< 50 % del precio de lista) se **mantienen** y se marcan con `precio_anomalo = 1` | Es lo que realmente se cobró; se notifican a negocio para revisar la carga de precios | 9 líneas, < 0,1 % del ingreso |
| Los clientes registrados sin compras se cuentan aparte | No son un error, pero distorsionan las medias por cliente | 1.078 clientes |

## Métricas

| Métrica | Definición | Dónde |
|---|---|---|
| **Importe vendido** | `cantidad × precio_unitario × (1 − descuento_pct / 100)` | `vw_lineas.importe_vendido` |
| **Ingreso neto** | Importe vendido − importe reembolsado por devoluciones | `vw_lineas.ingreso_neto` |
| **Coste** | `coste_unitario × (cantidad − unidades devueltas)`; lo devuelto vuelve al stock | `vw_lineas.coste` |
| **Margen bruto** | Ingreso neto − coste. No incluye gastos de envío, marketing ni estructura | `vw_lineas.margen_bruto` |
| **Margen %** | Margen bruto / ingreso neto (`fn_margen_pct`) | |
| **Ticket medio** | Media del importe vendido por pedido | `vw_pedidos` |
| **Entrega fuera de plazo** | Días entre pedido y entrega > plazo prometido de la provincia | `vw_pedidos.entrega_tarde` |
| **Tasa de devolución** | Unidades devueltas / unidades vendidas | |
| **ROAS** | Ingreso atribuido a la campaña / inversión | `07_operaciones_marketing.sql` |
| **ROI sobre margen** | (Margen atribuido − inversión) / inversión | `07_operaciones_marketing.sql` |
| **LTV 12 meses** | Ingreso (o margen) de un cliente en sus primeros 12 meses desde la 1ª compra; solo clientes con 12 meses de historia | `06_clientes.sql` C4 |
| **Retención mes N** | % de clientes de una cohorte (mes de 1ª compra) que compra en el mes N | `06_clientes.sql` C3 |
| **RFM** | Quintiles (NTILE 5) de recencia, frecuencia y valor monetario a 31/12/2025 | `06_clientes.sql` C1 |
| **Lift** (cesta) | P(B \| A) / P(B); > 1 indica que se compran juntos más de lo esperado por azar | `07_operaciones_marketing.sql` M3 |

## Atribución de campañas

Atribución simple por código: un pedido pertenece a una campaña si usó su código. No mide ventas incrementales (pedidos que se habrían producido igualmente), por lo que el ROI real puede ser menor.
