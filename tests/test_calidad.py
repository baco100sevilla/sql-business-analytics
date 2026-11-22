"""
Pruebas automatizadas sobre la base de datos ya cargada (ejecutar después de los scripts SQL).
Uso:  pytest -q
Se saltan automáticamente si no hay conexión a MySQL.
"""
import os
import sys
from pathlib import Path

import pytest
from sqlalchemy import create_engine, text

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python"))

MYSQL_URL = os.getenv("MYSQL_URL", "mysql+pymysql://analista:analista@localhost:3306/novashop?charset=utf8mb4")


@pytest.fixture(scope="module")
def engine():
    eng = create_engine(MYSQL_URL)
    try:
        with eng.connect() as c:
            c.execute(text("SELECT 1"))
    except Exception as exc:  # noqa: BLE001
        pytest.skip(f"Sin conexión a MySQL: {exc}")
    return eng


def escalar(engine, sql: str):
    with engine.connect() as c:
        return c.execute(text(sql)).scalar()


def test_sql_y_pandas_cuadran(engine):
    from analisis import conciliar
    comp = conciliar(engine)
    assert comp[["dif_ingreso", "dif_margen"]].abs().max().max() < 0.05


def test_vista_excluye_cancelados_y_duplicados(engine):
    validos = escalar(engine, "SELECT COUNT(*) FROM vw_pedidos_validos")
    entregados = escalar(engine, "SELECT COUNT(*) FROM pedidos WHERE estado = 'entregado'")
    duplicados = escalar(engine, """
        SELECT COUNT(*) FROM (
            SELECT p.estado, ROW_NUMBER() OVER (PARTITION BY p.cliente_id, p.fecha_pedido, t.imp ORDER BY p.pedido_id) rn
            FROM pedidos p
            JOIN (SELECT pedido_id, SUM(cantidad * precio_unitario) imp FROM lineas_pedido GROUP BY pedido_id) t
              USING (pedido_id)) d
        WHERE rn > 1 AND estado = 'entregado'""")
    assert duplicados > 0, "Se esperaban duplicados de prueba en los datos"
    assert validos == entregados - duplicados


def test_una_fila_por_pedido_en_vw_pedidos(engine):
    filas = escalar(engine, "SELECT COUNT(*) FROM vw_pedidos")
    distintos = escalar(engine, "SELECT COUNT(DISTINCT pedido_id) FROM vw_pedidos")
    assert filas == distintos


def test_lineas_cuadran_con_pedidos(engine):
    por_lineas = escalar(engine, "SELECT ROUND(SUM(ingreso_neto), 2) FROM vw_lineas")
    por_pedidos = escalar(engine, "SELECT ROUND(SUM(ingreso_neto), 2) FROM vw_pedidos")
    assert por_lineas == por_pedidos


def test_no_hay_devoluciones_imposibles(engine):
    assert escalar(engine, """
        SELECT COUNT(*) FROM devoluciones d
        JOIN lineas_pedido lp USING (pedido_id, linea)
        WHERE d.cantidad_devuelta > lp.cantidad""") == 0


def test_margen_entre_limites_razonables(engine):
    margen = escalar(engine, "SELECT 100 * SUM(margen_bruto) / SUM(ingreso_neto) FROM vw_lineas")
    assert 10 < float(margen) < 60


def test_tabla_agregada_igual_a_vista(engine):
    existe = escalar(engine, """
        SELECT COUNT(*) FROM information_schema.tables
        WHERE table_schema = 'novashop' AND table_name = 'agg_ventas_diarias'""")
    if not existe:
        pytest.skip("Ejecuta antes sql/09_optimizacion.sql")
    vista = escalar(engine, "SELECT ROUND(SUM(ingreso_neto), 2) FROM vw_lineas")
    agregado = escalar(engine, "SELECT ROUND(SUM(ingreso_neto), 2) FROM agg_ventas_diarias")
    assert vista == agregado
