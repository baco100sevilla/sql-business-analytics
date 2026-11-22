"""
analisis.py · Conciliación SQL vs pandas, gráficos y exportación de resultados.

1. CONCILIACIÓN: recalcula en pandas, a partir de las tablas originales, los ingresos y el margen
   anuales con las mismas reglas de negocio, y comprueba que coinciden con las vistas SQL.
   Si no cuadran, el script falla: es la prueba de que el SQL calcula lo que dice.
2. GRÁFICOS: genera las figuras del README en images/.
3. EXPORTACIÓN: guarda resultados clave en resultados/*.csv (listos para Power BI o Excel).

Conexión: variable de entorno MYSQL_URL
    mysql+pymysql://usuario:contraseña@localhost:3306/novashop?charset=utf8mb4
Uso:  python python/analisis.py
"""
from __future__ import annotations

import os
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from matplotlib.ticker import FuncFormatter
from sqlalchemy import create_engine, text

RAIZ = Path(__file__).resolve().parents[1]
IMAGENES = RAIZ / "images"
RESULTADOS = RAIZ / "resultados"
MYSQL_URL = os.getenv("MYSQL_URL", "mysql+pymysql://analista:analista@localhost:3306/novashop?charset=utf8mb4")

# Paleta (validada para daltonismo): azul = serie principal, naranja = comparación
AZUL, NARANJA = "#2a78d6", "#eb6834"
TINTA, TINTA_2, REJILLA, FONDO = "#0b0b0b", "#52514e", "#e6e5e0", "#fcfcfb"
SECUENCIAL = ["#fcfcfb", "#cde2fb", "#9ec5f4", "#6da7ec", "#3987e5", "#256abf", "#184f95", "#0d366b"]

plt.rcParams.update({
    "figure.facecolor": FONDO, "axes.facecolor": FONDO, "savefig.facecolor": FONDO,
    "axes.edgecolor": REJILLA, "axes.labelcolor": TINTA_2, "xtick.color": TINTA_2, "ytick.color": TINTA_2,
    "axes.titlecolor": TINTA, "axes.titlesize": 13, "axes.titleweight": "bold", "axes.titlelocation": "left",
    "font.size": 10, "axes.spines.top": False, "axes.spines.right": False, "axes.grid": True,
    "grid.color": REJILLA, "grid.linewidth": 0.8, "axes.axisbelow": True,
})
EUROS = FuncFormatter(lambda x, _: f"{x / 1000:,.0f} k€".replace(",", "."))


def redondear(serie: pd.Series, decimales: int = 2) -> pd.Series:
    """Redondeo half-up (como ROUND() de MySQL sobre DECIMAL), no el bancario de NumPy."""
    factor = 10 ** decimales
    return np.sign(serie) * np.floor(np.abs(serie) * factor + 0.5 + 1e-9) / factor


def leer(engine, sql: str) -> pd.DataFrame:
    return pd.read_sql(text(sql), engine)


# ---------------------------------------------------------------------------
# 1. Conciliación
# ---------------------------------------------------------------------------
def conciliar(engine) -> pd.DataFrame:
    pedidos = leer(engine, "SELECT pedido_id, cliente_id, fecha_pedido, estado FROM pedidos")
    lineas = leer(engine, "SELECT pedido_id, linea, producto_id, cantidad, precio_unitario, descuento_pct FROM lineas_pedido")
    productos = leer(engine, "SELECT producto_id, coste_unitario FROM productos")
    devol = leer(engine, "SELECT pedido_id, linea, cantidad_devuelta, importe_reembolsado FROM devoluciones")

    for col in ("precio_unitario", "descuento_pct"):
        lineas[col] = lineas[col].astype(float)
    productos["coste_unitario"] = productos["coste_unitario"].astype(float)
    devol["importe_reembolsado"] = devol["importe_reembolsado"].astype(float)

    # Duplicados: mismo cliente, mismo instante y mismo importe bruto -> se queda el de menor id
    importe = (lineas.assign(bruto=lineas.cantidad * lineas.precio_unitario)
               .groupby("pedido_id", as_index=False)["bruto"].sum())
    importe["bruto"] = importe["bruto"].round(2)
    ped = pedidos.merge(importe, on="pedido_id", validate="one_to_one").sort_values("pedido_id")
    duplicado = ped.duplicated(subset=["cliente_id", "fecha_pedido", "bruto"], keep="first")
    validos = ped.loc[~duplicado & (ped.estado == "entregado"), ["pedido_id", "fecha_pedido"]]
    print(f"Duplicados detectados en pandas: {int(duplicado.sum())}")

    df = (lineas.merge(validos, on="pedido_id", how="inner", validate="many_to_one")
                .merge(productos, on="producto_id", how="left", validate="many_to_one")
                .merge(devol, on=["pedido_id", "linea"], how="left", validate="one_to_one"))
    df[["cantidad_devuelta", "importe_reembolsado"]] = df[["cantidad_devuelta", "importe_reembolsado"]].fillna(0)
    # OJO: MySQL redondea DECIMAL "hacia arriba" en los ,5 (half-up) y NumPy usa redondeo bancario
    # (half-to-even). Con redondeo de NumPy la conciliación descuadra ~1-2 EUR al año.
    vendido = df.cantidad * df.precio_unitario * (1 - df.descuento_pct / 100)
    df["ingreso_neto"] = redondear(vendido - df.importe_reembolsado)
    df["margen_bruto"] = redondear(vendido - df.importe_reembolsado
                                   - df.coste_unitario * (df.cantidad - df.cantidad_devuelta))
    df["anio"] = pd.to_datetime(df.fecha_pedido).dt.year
    py = df.groupby("anio")[["ingreso_neto", "margen_bruto"]].sum().round(2)

    sql = leer(engine, """
        SELECT YEAR(fecha_pedido) AS anio, SUM(ingreso_neto) AS ingreso_neto, SUM(margen_bruto) AS margen_bruto
        FROM vw_pedidos GROUP BY YEAR(fecha_pedido)""").set_index("anio").astype(float).round(2)

    comp = py.merge(sql, left_index=True, right_index=True, suffixes=("_pandas", "_sql"))
    comp["dif_ingreso"] = (comp.ingreso_neto_pandas - comp.ingreso_neto_sql).round(2)
    comp["dif_margen"] = (comp.margen_bruto_pandas - comp.margen_bruto_sql).round(2)
    print("\nConciliación SQL vs pandas (EUR):")
    print(comp.to_string())
    assert comp[["dif_ingreso", "dif_margen"]].abs().max().max() < 0.05, "¡SQL y pandas no cuadran!"
    print("OK: las cifras de SQL y pandas coinciden.\n")
    return comp


# ---------------------------------------------------------------------------
# 2. Gráficos
# ---------------------------------------------------------------------------
def guardar(fig, nombre: str, fuente: str = "Fuente: base de datos NovaShop (datos sintéticos), 2023-2025") -> None:
    fig.text(0.01, 0.01, fuente, fontsize=8, color=TINTA_2)
    fig.tight_layout(rect=(0, 0.03, 1, 1))
    fig.savefig(IMAGENES / nombre, dpi=150)
    plt.close(fig)


def grafico_ingresos_mensuales(engine) -> pd.DataFrame:
    df = leer(engine, "SELECT mes, SUM(ingreso_neto) AS ingreso FROM vw_pedidos GROUP BY mes ORDER BY mes")
    df["mes"] = pd.to_datetime(df.mes)
    df["ingreso"] = df.ingreso.astype(float)
    df["media_3m"] = df.ingreso.rolling(3).mean()
    fig, ax = plt.subplots(figsize=(11, 4.6))
    ax.bar(df.mes, df.ingreso, width=22, color=AZUL, alpha=0.35, label="Ingreso neto mensual")
    ax.plot(df.mes, df.media_3m, color=AZUL, linewidth=2, label="Media móvil 3 meses")
    ax.yaxis.set_major_formatter(EUROS)
    ax.grid(axis="x", visible=False)
    picos = df.loc[df.groupby(df.mes.dt.year).ingreso.idxmax()]
    for _, r in picos.iterrows():
        ax.annotate(f"{r.ingreso / 1000:.0f} k€", (r.mes, r.ingreso), xytext=(0, 4),
                    textcoords="offset points", ha="center", fontsize=8, color=TINTA_2)
    ax.set_title("Los ingresos anuales se triplican en dos años, con el pico en Black Friday y Navidad")
    ax.legend(frameon=False, loc="upper left")
    guardar(fig, "01_ingresos_mensuales.png")
    return df


def grafico_categorias(engine) -> pd.DataFrame:
    df = leer(engine, """
        SELECT categoria, SUM(ingreso_neto) AS ingreso, SUM(margen_bruto) AS margen
        FROM vw_lineas GROUP BY categoria""")
    df[["ingreso", "margen"]] = df[["ingreso", "margen"]].astype(float)
    df["peso_ingresos"] = 100 * df.ingreso / df.ingreso.sum()
    df["peso_margen"] = 100 * df.margen / df.margen.sum()
    df["margen_pct"] = 100 * df.margen / df.ingreso
    df = df.sort_values("peso_ingresos")
    y = np.arange(len(df))
    fig, ax = plt.subplots(figsize=(10, 4.8))
    ax.barh(y + 0.2, df.peso_ingresos, height=0.38, color=AZUL, label="% de los ingresos")
    ax.barh(y - 0.2, df.peso_margen, height=0.38, color=NARANJA, label="% del margen bruto")
    ax.set_yticks(y, [f"{c}  ({m:.0f} % margen)" for c, m in zip(df.categoria, df.margen_pct)])
    for i, (a, b) in enumerate(zip(df.peso_ingresos, df.peso_margen)):
        ax.text(a + 0.5, i + 0.2, f"{a:.0f} %", va="center", fontsize=8, color=TINTA_2)
        ax.text(b + 0.5, i - 0.2, f"{b:.0f} %", va="center", fontsize=8, color=TINTA_2)
    ax.xaxis.set_major_formatter(FuncFormatter(lambda x, _: f"{x:.0f} %"))
    ax.grid(axis="y", visible=False)
    ax.set_title("Electrónica genera el 40 % de los ingresos pero solo una cuarta parte del margen")
    ax.legend(frameon=False, loc="lower right")
    guardar(fig, "02_ingresos_vs_margen_categoria.png")
    return df


def grafico_descuentos(engine) -> pd.DataFrame:
    df = leer(engine, """
        SELECT CASE WHEN descuento_pct = 0 THEN '0 %' WHEN descuento_pct <= 10 THEN '1-10 %'
                    WHEN descuento_pct <= 20 THEN '11-20 %' ELSE '> 20 %' END AS tramo,
               MIN(descuento_pct) AS orden,
               100 * SUM(margen_bruto) / SUM(ingreso_neto) AS total,
               100 * SUM(CASE WHEN categoria = 'Electrónica' THEN margen_bruto END)
                   / SUM(CASE WHEN categoria = 'Electrónica' THEN ingreso_neto END) AS electronica
        FROM vw_lineas GROUP BY tramo ORDER BY orden""")
    df[["total", "electronica"]] = df[["total", "electronica"]].astype(float)
    x = np.arange(len(df))
    fig, ax = plt.subplots(figsize=(9, 4.4))
    ax.bar(x - 0.2, df.total, width=0.38, color=AZUL, label="Todas las categorías")
    ax.bar(x + 0.2, df.electronica, width=0.38, color=NARANJA, label="Electrónica")
    for i, (a, b) in enumerate(zip(df.total, df.electronica)):
        ax.text(i - 0.2, a + (0.8 if a >= 0 else -2.5), f"{a:.1f} %", ha="center", fontsize=8, color=TINTA_2)
        ax.text(i + 0.2, b + (0.8 if b >= 0 else -2.5), f"{b:.1f} %", ha="center", fontsize=8, color=TINTA_2)
    ax.axhline(0, color=TINTA_2, linewidth=0.8)
    ax.set_ylim(min(0, df.electronica.min()) - 5, df.total.max() + 5)
    ax.set_xticks(x, df.tramo)
    ax.set_xlabel("Descuento aplicado en la línea")
    ax.yaxis.set_major_formatter(FuncFormatter(lambda v, _: f"{v:.0f} %"))
    ax.set_ylabel("Margen bruto sobre ingreso neto")
    ax.grid(axis="x", visible=False)
    ax.set_title("Con descuentos de más del 20 %, Electrónica vende a pérdida")
    ax.legend(frameon=False)
    guardar(fig, "03_descuento_vs_margen.png")
    return df


def grafico_cohortes(engine) -> pd.DataFrame:
    df = leer(engine, """
        WITH primera AS (SELECT cliente_id, MIN(mes) AS cohorte FROM vw_pedidos GROUP BY cliente_id)
        SELECT DISTINCT p.cliente_id, DATE_FORMAT(pr.cohorte, '%Y-%m') AS cohorte,
               TIMESTAMPDIFF(MONTH, pr.cohorte, p.mes) AS m
        FROM vw_pedidos p JOIN primera pr USING (cliente_id)""")
    tam = df[df.m == 0].groupby("cohorte").cliente_id.nunique()
    tabla = (df[df.m.between(1, 12)].groupby(["cohorte", "m"]).cliente_id.nunique()
             .unstack().reindex(columns=range(1, 13)).div(tam, axis=0) * 100)
    # Ocultar celdas aún no observables (cohortes recientes)
    for cohorte in tabla.index:
        meses_hasta_corte = (2025 - int(cohorte[:4])) * 12 + (12 - int(cohorte[5:]))
        tabla.loc[cohorte, tabla.columns > meses_hasta_corte] = np.nan
    trimestral = tabla.groupby(lambda c: f"{c[:4]}-T{(int(c[5:]) - 1) // 3 + 1}").mean()
    fig, ax = plt.subplots(figsize=(10, 4.8))
    cmap = matplotlib.colors.LinearSegmentedColormap.from_list("azul", SECUENCIAL)
    cmap.set_bad(FONDO)
    im = ax.imshow(trimestral.values, cmap=cmap, aspect="auto", vmin=0, vmax=30)
    ax.set_xticks(range(12), [f"M{m}" for m in range(1, 13)])
    ax.set_yticks(range(len(trimestral)), trimestral.index)
    ax.grid(False)
    for (i, j), v in np.ndenumerate(trimestral.values):
        if not np.isnan(v):
            ax.text(j, i, f"{v:.0f}", ha="center", va="center", fontsize=8,
                    color="white" if v > 18 else TINTA)
    ax.set_xlabel("Meses desde la primera compra")
    ax.set_title("Retención: 1 de cada 6 clientes vuelve al mes siguiente; al año, menos de 1 de cada 10")
    fig.colorbar(im, ax=ax, label="% de la cohorte que compra ese mes", shrink=0.8)
    guardar(fig, "04_cohortes_retencion.png")
    return trimestral.round(1)


def grafico_campanas(engine) -> pd.DataFrame:
    df = leer(engine, """
        WITH a AS (SELECT campana_id, SUM(margen_bruto) AS margen, SUM(ingreso_neto) AS ingreso
                   FROM vw_pedidos WHERE campana_id IS NOT NULL GROUP BY campana_id)
        SELECT TRIM(REGEXP_REPLACE(c.nombre, '[0-9]{4}$', '')) AS tipo,
               SUM(c.inversion) AS inversion, SUM(a.ingreso) AS ingreso, SUM(a.margen) AS margen
        FROM campanas c LEFT JOIN a USING (campana_id) GROUP BY tipo""")
    df[["inversion", "ingreso", "margen"]] = df[["inversion", "ingreso", "margen"]].astype(float)
    df["roi"] = 100 * (df.margen - df.inversion) / df.inversion
    df = df.sort_values("roi")
    fig, ax = plt.subplots(figsize=(9, 4.2))
    colores = [AZUL if r >= 0 else NARANJA for r in df.roi]
    ax.barh(df.tipo, df.roi, color=colores, height=0.55)
    for i, (r, ing) in enumerate(zip(df.roi, df.ingreso)):
        ax.text(r + (3 if r >= 0 else -3), i, f"{r:+.0f} %  ·  {ing / 1000:.0f} k€ ingreso",
                va="center", ha="left" if r >= 0 else "right", fontsize=8, color=TINTA_2)
    ax.axvline(0, color=TINTA_2, linewidth=0.8)
    ax.set_xlim(df.roi.min() - 75, df.roi.max() + 75)
    ax.xaxis.set_major_formatter(FuncFormatter(lambda v, _: f"{v:.0f} %"))
    ax.set_xlabel("ROI sobre margen = (margen atribuido - inversión) / inversión")
    ax.grid(axis="y", visible=False)
    ax.set_title("Black Friday es la campaña que más vende, pero no recupera la inversión")
    guardar(fig, "05_roi_campanas.png")
    return df


# ---------------------------------------------------------------------------
def main() -> None:
    IMAGENES.mkdir(exist_ok=True)
    RESULTADOS.mkdir(exist_ok=True)
    engine = create_engine(MYSQL_URL)

    conciliar(engine).to_csv(RESULTADOS / "conciliacion_sql_pandas.csv")
    grafico_ingresos_mensuales(engine).to_csv(RESULTADOS / "ingresos_mensuales.csv", index=False)
    grafico_categorias(engine).round(2).to_csv(RESULTADOS / "rentabilidad_categorias.csv", index=False)
    grafico_descuentos(engine).round(2).to_csv(RESULTADOS / "descuento_vs_margen.csv", index=False)
    grafico_cohortes(engine).to_csv(RESULTADOS / "retencion_cohortes_trimestral.csv")
    grafico_campanas(engine).round(2).to_csv(RESULTADOS / "roi_campanas.csv", index=False)
    print(f"Gráficos en {IMAGENES} y resultados en {RESULTADOS}")


if __name__ == "__main__":
    main()
