"""
generar_datos.py · Genera datos SINTÉTICOS realistas para la tienda online NovaShop (2023-2025).

Salida: sql/02_datos.sql (INSERT masivos listos para MySQL).
Reproducible: misma semilla -> mismos datos.

Patrones de negocio que se simulan a propósito (y que el análisis debe descubrir):
- Estacionalidad: rebajas de enero, valle en agosto, pico de Black Friday y Navidad.
- Crecimiento de la base de clientes y cambio de mix de canales (más redes sociales).
- Categorías con márgenes y tasas de devolución muy distintas (Electrónica: mucho volumen, poco margen;
  Moda: muchas devoluciones; Belleza: alta recompra).
- Productos complementarios que se compran juntos (análisis de cesta).
- Los retrasos en la entrega aumentan las devoluciones y reducen la recompra.
- Campañas con retorno muy diferente.

Uso:  python python/generar_datos.py
"""
from __future__ import annotations

import random
from datetime import date, datetime, timedelta
from pathlib import Path

import numpy as np

SEMILLA = 42
INICIO = date(2023, 1, 1)
FIN = date(2025, 12, 31)
N_CLIENTES = 9000
SALIDA = Path(__file__).resolve().parents[1] / "sql" / "02_datos.sql"

rng = np.random.default_rng(SEMILLA)
random.seed(SEMILLA)

# ---------------------------------------------------------------------------
# Dimensiones
# ---------------------------------------------------------------------------
# (provincia, comunidad, zona, plazo prometido, peso aproximado por población)
PROVINCIAS = [
    ("Almería", "Andalucía", "Peninsula", 4, 7), ("Cádiz", "Andalucía", "Peninsula", 4, 12),
    ("Córdoba", "Andalucía", "Peninsula", 4, 8), ("Granada", "Andalucía", "Peninsula", 4, 9),
    ("Huelva", "Andalucía", "Peninsula", 4, 5), ("Jaén", "Andalucía", "Peninsula", 4, 6),
    ("Málaga", "Andalucía", "Peninsula", 4, 17), ("Sevilla", "Andalucía", "Peninsula", 4, 19),
    ("Huesca", "Aragón", "Peninsula", 4, 2), ("Teruel", "Aragón", "Peninsula", 4, 1),
    ("Zaragoza", "Aragón", "Peninsula", 4, 10), ("Asturias", "Asturias", "Peninsula", 4, 10),
    ("Illes Balears", "Illes Balears", "Baleares", 5, 12), ("Las Palmas", "Canarias", "Canarias", 8, 11),
    ("Santa Cruz de Tenerife", "Canarias", "Canarias", 8, 10), ("Cantabria", "Cantabria", "Peninsula", 4, 6),
    ("Albacete", "Castilla-La Mancha", "Peninsula", 4, 4), ("Ciudad Real", "Castilla-La Mancha", "Peninsula", 4, 5),
    ("Cuenca", "Castilla-La Mancha", "Peninsula", 4, 2), ("Guadalajara", "Castilla-La Mancha", "Peninsula", 4, 3),
    ("Toledo", "Castilla-La Mancha", "Peninsula", 4, 7), ("Ávila", "Castilla y León", "Peninsula", 4, 2),
    ("Burgos", "Castilla y León", "Peninsula", 4, 4), ("León", "Castilla y León", "Peninsula", 4, 4),
    ("Palencia", "Castilla y León", "Peninsula", 4, 2), ("Salamanca", "Castilla y León", "Peninsula", 4, 3),
    ("Segovia", "Castilla y León", "Peninsula", 4, 2), ("Soria", "Castilla y León", "Peninsula", 4, 1),
    ("Valladolid", "Castilla y León", "Peninsula", 4, 5), ("Zamora", "Castilla y León", "Peninsula", 4, 2),
    ("Barcelona", "Cataluña", "Peninsula", 4, 58), ("Girona", "Cataluña", "Peninsula", 4, 8),
    ("Lleida", "Cataluña", "Peninsula", 4, 4), ("Tarragona", "Cataluña", "Peninsula", 4, 8),
    ("Alicante", "Comunitat Valenciana", "Peninsula", 4, 19), ("Castellón", "Comunitat Valenciana", "Peninsula", 4, 6),
    ("Valencia", "Comunitat Valenciana", "Peninsula", 4, 27), ("Badajoz", "Extremadura", "Peninsula", 4, 7),
    ("Cáceres", "Extremadura", "Peninsula", 4, 4), ("A Coruña", "Galicia", "Peninsula", 4, 11),
    ("Lugo", "Galicia", "Peninsula", 4, 3), ("Ourense", "Galicia", "Peninsula", 4, 3),
    ("Pontevedra", "Galicia", "Peninsula", 4, 9), ("Madrid", "Comunidad de Madrid", "Peninsula", 2, 70),
    ("Murcia", "Región de Murcia", "Peninsula", 4, 15), ("Navarra", "Navarra", "Peninsula", 4, 7),
    ("Álava", "País Vasco", "Peninsula", 4, 3), ("Gipuzkoa", "País Vasco", "Peninsula", 4, 7),
    ("Bizkaia", "País Vasco", "Peninsula", 4, 11), ("La Rioja", "La Rioja", "Peninsula", 4, 3),
    ("Ceuta", "Ceuta", "Ceuta y Melilla", 8, 1), ("Melilla", "Melilla", "Ceuta y Melilla", 8, 1),
]
# Días reales medios de tránsito por zona (media, desviación) -> islas incumplen más a menudo
TRANSITO = {"Peninsula": (1.8, 0.9), "Baleares": (3.8, 1.5), "Canarias": (6.8, 2.4), "Ceuta y Melilla": (7.0, 2.4)}

CANALES = ["Orgánico", "SEM", "Redes sociales", "Email", "Afiliados", "Referido"]
# Mezcla de captación por año (cambia con el tiempo)
MIX_CANAL = {
    2023: [0.30, 0.25, 0.15, 0.10, 0.12, 0.08],
    2024: [0.27, 0.23, 0.22, 0.09, 0.11, 0.08],
    2025: [0.24, 0.20, 0.30, 0.08, 0.10, 0.08],
}
# Calidad del cliente según canal: (multiplicador de frecuencia, abandono mensual)
CALIDAD_CANAL = {
    "Orgánico": (1.10, 0.050), "SEM": (0.90, 0.070), "Redes sociales": (0.80, 0.085),
    "Email": (1.25, 0.040), "Afiliados": (0.75, 0.090), "Referido": (1.35, 0.035),
}

CATEGORIAS = ["Electrónica", "Moda", "Hogar", "Deportes", "Belleza", "Juguetes", "Libros"]
# categoria -> (tasa base de devolución, peso de preferencia)
PERFIL_CATEGORIA = {
    "Electrónica": (0.055, 0.22), "Moda": (0.19, 0.22), "Hogar": (0.05, 0.16), "Deportes": (0.08, 0.13),
    "Belleza": (0.02, 0.12), "Juguetes": (0.04, 0.08), "Libros": (0.012, 0.07),
}
# (categoria, tipo, precio min, precio max, margen min, margen max, nº SKUs, complementos)
TIPOS = [
    ("Electrónica", "Smartphone", 199, 899, 0.08, 0.16, 4, ["Funda smartphone", "Cargador USB-C"]),
    ("Electrónica", "Tablet", 149, 599, 0.10, 0.18, 3, ["Funda tablet"]),
    ("Electrónica", "Portátil", 449, 1299, 0.07, 0.14, 3, ["Ratón inalámbrico", "Mochila portátil"]),
    ("Electrónica", "Auriculares Bluetooth", 29, 249, 0.25, 0.40, 4, []),
    ("Electrónica", "Smartwatch", 79, 349, 0.18, 0.30, 3, ["Correa smartwatch"]),
    ("Electrónica", "Funda smartphone", 9, 29, 0.55, 0.70, 3, []),
    ("Electrónica", "Cargador USB-C", 12, 39, 0.50, 0.65, 2, []),
    ("Electrónica", "Funda tablet", 14, 39, 0.50, 0.65, 2, []),
    ("Electrónica", "Ratón inalámbrico", 12, 59, 0.40, 0.55, 2, []),
    ("Electrónica", "Mochila portátil", 25, 79, 0.45, 0.60, 2, []),
    ("Electrónica", "Correa smartwatch", 9, 29, 0.55, 0.70, 2, []),
    ("Moda", "Zapatillas urbanas", 39, 129, 0.40, 0.55, 4, ["Calcetines pack"]),
    ("Moda", "Chaqueta", 49, 189, 0.45, 0.60, 4, []),
    ("Moda", "Vaqueros", 29, 89, 0.45, 0.60, 4, ["Cinturón piel"]),
    ("Moda", "Camiseta", 9, 35, 0.50, 0.65, 4, []),
    ("Moda", "Vestido", 25, 99, 0.45, 0.60, 3, []),
    ("Moda", "Calcetines pack", 6, 15, 0.55, 0.70, 2, []),
    ("Moda", "Cinturón piel", 15, 45, 0.55, 0.70, 2, []),
    ("Hogar", "Cafetera", 39, 399, 0.20, 0.35, 3, ["Café en grano 1 kg"]),
    ("Hogar", "Robot aspirador", 149, 599, 0.15, 0.28, 3, []),
    ("Hogar", "Sartenes set", 29, 119, 0.35, 0.50, 3, []),
    ("Hogar", "Ropa de cama", 25, 99, 0.40, 0.55, 3, []),
    ("Hogar", "Lámpara LED", 15, 89, 0.40, 0.55, 3, []),
    ("Hogar", "Café en grano 1 kg", 12, 28, 0.30, 0.45, 2, []),
    ("Deportes", "Zapatillas running", 59, 179, 0.35, 0.50, 4, ["Calcetines técnicos"]),
    ("Deportes", "Esterilla yoga", 15, 59, 0.45, 0.60, 2, ["Bloques yoga"]),
    ("Deportes", "Mancuernas set", 25, 149, 0.30, 0.45, 2, []),
    ("Deportes", "Bicicleta estática", 199, 699, 0.18, 0.30, 2, []),
    ("Deportes", "Calcetines técnicos", 8, 19, 0.55, 0.70, 2, []),
    ("Deportes", "Bloques yoga", 9, 25, 0.55, 0.70, 2, []),
    ("Belleza", "Champú", 6, 25, 0.50, 0.65, 3, ["Acondicionador"]),
    ("Belleza", "Acondicionador", 6, 25, 0.50, 0.65, 3, []),
    ("Belleza", "Crema facial", 12, 69, 0.55, 0.70, 4, ["Sérum facial"]),
    ("Belleza", "Sérum facial", 15, 59, 0.60, 0.72, 2, []),
    ("Belleza", "Perfume", 29, 119, 0.40, 0.55, 3, []),
    ("Juguetes", "Juego de mesa", 15, 59, 0.35, 0.50, 4, []),
    ("Juguetes", "Construcción bloques", 19, 149, 0.30, 0.45, 3, []),
    ("Juguetes", "Muñeco articulado", 12, 49, 0.35, 0.50, 3, []),
    ("Libros", "Novela", 9, 24, 0.25, 0.35, 5, []),
    ("Libros", "Libro técnico", 19, 59, 0.25, 0.35, 3, []),
    ("Libros", "Libro infantil", 8, 22, 0.25, 0.35, 3, []),
]
MARCAS = ["Nova", "Altea", "Boreal", "Cierzo", "Duna", "Ébano", "Fénix", "Garza"]

# Estacionalidad mensual de la demanda (1 = media)
ESTACIONALIDAD = {1: 1.10, 2: 0.85, 3: 0.90, 4: 0.95, 5: 0.95, 6: 0.95,
                  7: 1.05, 8: 0.70, 9: 0.90, 10: 0.95, 11: 1.45, 12: 1.55}
# Peso extra de cada categoría por mes (juguetes en diciembre, deportes en enero, moda en rebajas)
ESTACIONALIDAD_CATEGORIA = {("Juguetes", 12): 3.5, ("Juguetes", 11): 1.8, ("Deportes", 1): 1.8,
                            ("Moda", 1): 1.4, ("Moda", 7): 1.4, ("Electrónica", 11): 1.6}


# Distribución horaria de los pedidos (más actividad por la tarde-noche)
PESO_HORA = np.array([1, 1, 1, 1, 1, 1, 2, 3, 4, 5, 6, 6, 7, 6, 5, 5, 6, 7, 8, 9, 10, 9, 6, 3], dtype=float)
PESO_HORA /= PESO_HORA.sum()


def fmt(v) -> str:
    """Convierte un valor Python a literal SQL."""
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if isinstance(v, (int, np.integer)):
        return str(int(v))
    if isinstance(v, (float, np.floating)):
        return f"{float(v):.2f}"
    if isinstance(v, datetime):
        return f"'{v:%Y-%m-%d %H:%M:%S}'"
    if isinstance(v, date):
        return f"'{v:%Y-%m-%d}'"
    return "'" + str(v).replace("'", "''") + "'"


def inserts(tabla: str, columnas: list[str], filas: list[tuple], lote: int = 1000) -> str:
    out = []
    for i in range(0, len(filas), lote):
        valores = ",\n".join("(" + ", ".join(fmt(v) for v in f) + ")" for f in filas[i:i + lote])
        out.append(f"INSERT INTO {tabla} ({', '.join(columnas)}) VALUES\n{valores};")
    return "\n".join(out) + "\n\n"


# ---------------------------------------------------------------------------
# Construcción de dimensiones
# ---------------------------------------------------------------------------
provincias = [(i + 1, p[0], p[1], p[2], p[3]) for i, p in enumerate(PROVINCIAS)]
peso_prov = np.array([p[4] for p in PROVINCIAS], dtype=float)
peso_prov /= peso_prov.sum()
zona_prov = {i + 1: p[2] for i, p in enumerate(PROVINCIAS)}
plazo_prov = {i + 1: p[3] for i, p in enumerate(PROVINCIAS)}

canales = [(i + 1, c) for i, c in enumerate(CANALES)]
categorias = [(i + 1, c) for i, c in enumerate(CATEGORIAS)]
cat_id = {c: i + 1 for i, c in enumerate(CATEGORIAS)}

productos = []       # (id, nombre, categoria_id, precio, coste, activo)
prod_info = {}       # id -> dict
ids_por_tipo: dict[str, list[int]] = {}
pid = 1
for categoria, tipo, pmin, pmax, mmin, mmax, n, _ in TIPOS:
    for k in range(n):
        precio = round(float(rng.uniform(pmin, pmax)), 0) - 0.01
        margen = float(rng.uniform(mmin, mmax))
        coste = round(precio * (1 - margen), 2)
        marca = MARCAS[(pid + k) % len(MARCAS)]
        nombre = f"{tipo} {marca} {k + 1:02d}"
        activo = not (rng.random() < 0.06)
        productos.append((pid, nombre, cat_id[categoria], precio, coste, activo))
        prod_info[pid] = {"categoria": categoria, "tipo": tipo, "precio": precio, "coste": coste}
        ids_por_tipo.setdefault(tipo, []).append(pid)
        pid += 1
complementos = {t[1]: t[7] for t in TIPOS}
ids_por_categoria: dict[str, list[int]] = {}
for p, info in prod_info.items():
    ids_por_categoria.setdefault(info["categoria"], []).append(p)
# Popularidad de cada producto dentro de su categoría (unos pocos se venden mucho: Pareto)
popularidad = {p: float(rng.pareto(1.6) + 0.2) for p in prod_info}

# Campañas: (nombre, canal, inicio, fin, descuento, inversión, probabilidad de usarla en su ventana)
campanas = []
cid = 1
for anio in (2023, 2024, 2025):
    bf_ini = date(anio, 11, 1) + timedelta(days=(4 - date(anio, 11, 1).weekday()) % 7 + 21)  # 4º viernes
    plan = [
        (f"Rebajas de enero {anio}", "Email", date(anio, 1, 7), date(anio, 1, 31), 20, 3000, 0.50),
        (f"Primavera influencers {anio}", "Redes sociales", date(anio, 4, 10), date(anio, 4, 30), 15, 9000, 0.18),
        (f"Vuelta al cole {anio}", "SEM", date(anio, 9, 1), date(anio, 9, 20), 10, 3500, 0.30),
        (f"Black Friday {anio}", "Email", bf_ini - timedelta(days=3), bf_ini + timedelta(days=3), 25, 5000, 0.85),
        (f"Navidad {anio}", "SEM", date(anio, 12, 1), date(anio, 12, 22), 10, 6000, 0.45),
    ]
    for nombre, canal, ini, fin, dto, inv, prob in plan:
        inv = round(inv * (1 + 0.15 * (anio - 2023)) * float(rng.uniform(0.9, 1.1)), 2)
        campanas.append((cid, nombre, CANALES.index(canal) + 1, ini, fin, float(dto), inv, prob))
        cid += 1


def campana_en(fecha: date):
    for c in campanas:
        if c[3] <= fecha <= c[4]:
            return c
    return None


def es_black_friday(fecha: date) -> bool:
    c = campana_en(fecha)
    return c is not None and c[1].startswith("Black Friday")


# ---------------------------------------------------------------------------
# Clientes
# ---------------------------------------------------------------------------
dias_totales = (FIN - INICIO).days
# Altas con crecimiento: densidad creciente en el tiempo (más altas en 2025 que en 2023)
u = rng.random(N_CLIENTES)
offset_dias = (np.sqrt(0.35 ** 2 + u * (1 - 0.35 ** 2)) - 0.35) / (1 - 0.35) * (dias_totales - 20)
clientes = []
cli_info = {}
for i, off in enumerate(sorted(offset_dias)):
    cliente_id = i + 1
    alta = INICIO + timedelta(days=int(off))
    canal = rng.choice(len(CANALES), p=MIX_CANAL[alta.year]) + 1
    provincia = int(rng.choice(len(PROVINCIAS), p=peso_prov)) + 1
    edad = int(np.clip(rng.normal(38, 11), 18, 80))
    genero = rng.choice(["F", "M", "NS"], p=[0.52, 0.44, 0.04])
    clientes.append((cliente_id, alta, alta.year - edad, genero, provincia, int(canal)))
    nombre_canal = CANALES[canal - 1]
    freq_mult, churn = CALIDAD_CANAL[nombre_canal]
    fav = rng.choice(CATEGORIAS, p=[PERFIL_CATEGORIA[c][1] for c in CATEGORIAS])
    cli_info[cliente_id] = {
        "alta": alta, "provincia": provincia, "canal": nombre_canal,
        "lambda_anual": float(rng.lognormal(mean=np.log(2.2), sigma=0.7)) * freq_mult,
        "churn": churn, "fav": fav,
        "fav_peso": 0.85 if fav == "Belleza" else 0.55,  # Belleza: clientes muy fieles a la categoría
        "compra_inicial": rng.random() < 0.88,          # ~12 % se registra y nunca compra
    }

# ---------------------------------------------------------------------------
# Pedidos, líneas y devoluciones
# ---------------------------------------------------------------------------
pedidos, lineas, devoluciones = [], [], []
pedido_id = 1


def elegir_producto(categoria: str) -> int:
    ids = ids_por_categoria[categoria]
    pesos = np.array([popularidad[p] for p in ids])
    return int(rng.choice(ids, p=pesos / pesos.sum()))


def elegir_categoria(info: dict, mes: int) -> str:
    if rng.random() < info["fav_peso"]:
        return info["fav"]
    pesos = np.array([PERFIL_CATEGORIA[c][1] * ESTACIONALIDAD_CATEGORIA.get((c, mes), 1.0) for c in CATEGORIAS])
    return str(rng.choice(CATEGORIAS, p=pesos / pesos.sum()))


def factor_precio(fecha: date) -> float:
    # Inflación de precios ~3 % anual respecto al precio de lista (que es el de 2025)
    anios = (fecha - date(2025, 7, 1)).days / 365
    return 1 + 0.03 * anios


def crear_pedido(cliente_id: int, fecha: datetime, info: dict) -> bool:
    """Crea un pedido completo. Devuelve True si hubo retraso en la entrega."""
    global pedido_id
    d = fecha.date()
    camp = campana_en(d)
    usa_camp = camp is not None and rng.random() < camp[7]
    descuento_campana = camp[5] if usa_camp else 0.0
    bf = es_black_friday(d)

    # Líneas
    n_lineas = 1 + int(rng.poisson(0.55))
    cat = elegir_categoria(info, d.month)
    productos_pedido = [elegir_producto(cat)]
    for _ in range(n_lineas - 1):
        productos_pedido.append(elegir_producto(elegir_categoria(info, d.month)))
    # Complementos (cesta): probabilidad alta de añadir el accesorio del producto principal
    for p in list(productos_pedido):
        for comp in complementos.get(prod_info[p]["tipo"], []):
            if rng.random() < 0.32:
                productos_pedido.append(int(rng.choice(ids_por_tipo[comp])))
    productos_pedido = list(dict.fromkeys(productos_pedido))[:6]

    subtotal = 0.0
    filas_linea = []
    for n, p in enumerate(productos_pedido, start=1):
        precio = round(prod_info[p]["precio"] * factor_precio(d), 2)
        cant = 1 if precio > 60 else int(rng.choice([1, 1, 1, 2, 2, 3]))
        dto = descuento_campana
        if dto == 0 and rng.random() < 0.08:          # promociones sueltas de producto
            dto = float(rng.choice([5, 10, 15]))
        subtotal += cant * precio * (1 - dto / 100)
        filas_linea.append([pedido_id, n, p, cant, precio, dto])

    metodo_p = [0.55, 0.20, 0.10 + 0.04 * (d.year - 2023), 0.06, 0.09 - 0.04 * (d.year - 2023)]
    metodo = str(rng.choice(["tarjeta", "paypal", "bizum", "contrareembolso", "transferencia"], p=metodo_p))
    p_cancel = 0.10 if metodo == "contrareembolso" else 0.025
    estado = "cancelado" if rng.random() < p_cancel else "entregado"
    envio_gastos = 0.0 if subtotal >= 50 else 4.95
    dispositivo = "app" if rng.random() < (0.30 + 0.08 * (d.year - 2023) + (0.10 if fecha.weekday() >= 5 else 0)) else "web"

    fecha_envio = fecha_entrega = None
    retraso = False
    if estado == "entregado":
        fecha_envio = d + timedelta(days=int(rng.choice([0, 1, 1, 2])) + (2 if bf else 0))
        media, sd = TRANSITO[zona_prov[info["provincia"]]]
        transito = max(1, round(rng.normal(media + (1.5 if bf else 0), sd)))
        fecha_entrega = fecha_envio + timedelta(days=transito)
        retraso = (fecha_entrega - d).days > plazo_prov[info["provincia"]]

    pedidos.append((pedido_id, cliente_id, fecha, dispositivo, metodo, estado,
                    camp[0] if usa_camp else None, envio_gastos, fecha_envio, fecha_entrega))
    for fl in filas_linea:
        lineas.append(tuple(fl))
        if estado != "entregado":
            continue
        categoria = prod_info[fl[2]]["categoria"]
        p_dev = PERFIL_CATEGORIA[categoria][0] * (2.2 if retraso else 1.0)
        if rng.random() < p_dev and fecha_entrega + timedelta(days=30) <= FIN + timedelta(days=30):
            cant_dev = fl[3] if fl[3] == 1 or rng.random() < 0.7 else 1
            if categoria == "Moda":
                motivo = str(rng.choice(["talla/ajuste", "no cumple expectativas", "defectuoso"], p=[0.65, 0.25, 0.10]))
            elif retraso and rng.random() < 0.5:
                motivo = "llegó tarde"
            else:
                motivo = str(rng.choice(["defectuoso", "no cumple expectativas", "error en pedido"], p=[0.40, 0.45, 0.15]))
            reembolso = round(cant_dev * fl[4] * (1 - fl[5] / 100), 2)
            fdev = fecha_entrega + timedelta(days=int(rng.integers(2, 25)))
            devoluciones.append((fl[0], fl[1], fdev, cant_dev, motivo, reembolso))
    pedido_id += 1
    return retraso


for cliente_id, info in cli_info.items():
    activo = True
    churn = info["churn"]
    lam = info["lambda_anual"]
    cursor = info["alta"]
    if info["compra_inicial"]:
        hora = int(rng.choice(24, p=PESO_HORA))
        retraso = crear_pedido(cliente_id, datetime(cursor.year, cursor.month, cursor.day, hora, int(rng.integers(60))), info)  # noqa: DTZ001 (DATETIME local, sin zona)
        if retraso:
            churn *= 1.8      # una mala primera experiencia reduce mucho la recompra
    else:
        continue
    # Meses siguientes
    mes = date(cursor.year, cursor.month, 1)
    while activo:
        mes = (mes.replace(day=28) + timedelta(days=4)).replace(day=1)
        if mes > FIN:
            break
        if rng.random() < churn:
            break
        n = rng.poisson(lam / 12 * ESTACIONALIDAD[mes.month])
        dias_mes = ((mes.replace(day=28) + timedelta(days=4)).replace(day=1) - mes).days
        for _ in range(n):
            dia = int(rng.integers(1, dias_mes + 1))
            # En noviembre se concentra la demanda en la semana de Black Friday
            if mes.month == 11 and rng.random() < 0.45:
                bf = next(c for c in campanas if c[1] == f"Black Friday {mes.year}")
                dia = (bf[3] + timedelta(days=int(rng.integers(0, 7)))).day
            hora = int(rng.choice(24, p=PESO_HORA))
            f = datetime(mes.year, mes.month, dia, hora, int(rng.integers(60)))  # noqa: DTZ001
            if crear_pedido(cliente_id, f, info):
                churn = min(churn * 1.3, 0.5)

# ---------------------------------------------------------------------------
# Errores de datos realistas (los debe detectar sql/03_calidad_datos.sql)
# ---------------------------------------------------------------------------
# 1) Pedidos duplicados por "doble clic": mismo cliente, misma fecha y mismas líneas
entregados = [pd_ for pd_ in pedidos if pd_[5] == "entregado"]
for original in random.sample(entregados, 14):
    dup = (pedido_id,) + original[1:]
    pedidos.append(dup)
    for l in [l for l in lineas if l[0] == original[0]]:
        lineas.append((pedido_id,) + l[1:])
    pedido_id += 1
# 2) Precios mal cargados: falta un dígito (precio dividido entre 10) en algunas líneas
for idx in rng.choice(len(lineas), 9, replace=False):
    l = list(lineas[idx])
    l[4] = round(l[4] / 10, 2)
    lineas[idx] = tuple(l)

# Reordenar pedidos por fecha y renumerar (más natural en una base de datos real)
orden = sorted(range(len(pedidos)), key=lambda i: (pedidos[i][2], pedidos[i][0]))
nuevo_id = {pedidos[i][0]: n + 1 for n, i in enumerate(orden)}
pedidos = [(nuevo_id[p[0]],) + p[1:] for p in (pedidos[i] for i in orden)]
lineas = sorted(((nuevo_id[l[0]],) + l[1:] for l in lineas), key=lambda x: (x[0], x[1]))
devoluciones = sorted(((nuevo_id[d[0]],) + d[1:] for d in devoluciones), key=lambda x: (x[0], x[1]))
# Las devoluciones posteriores al cierre del periodo no se han producido todavía
devoluciones = [d for d in devoluciones if d[2] <= FIN]

# ---------------------------------------------------------------------------
# Escritura
# ---------------------------------------------------------------------------
SALIDA.parent.mkdir(parents=True, exist_ok=True)
with SALIDA.open("w", encoding="utf-8") as f:
    f.write("-- 02_datos.sql · Datos SINTÉTICOS generados por python/generar_datos.py (semilla 42)\n")
    f.write("-- dialect: mysql\nSET NAMES utf8mb4;\nUSE novashop;\nSET autocommit = 0;\nSET unique_checks = 0;\nSET foreign_key_checks = 0;\n\n")
    f.write(inserts("provincias", ["provincia_id", "provincia", "comunidad", "zona_envio", "plazo_prometido_dias"], provincias))
    f.write(inserts("canales_adquisicion", ["canal_id", "canal"], canales))
    f.write(inserts("categorias", ["categoria_id", "categoria"], categorias))
    f.write(inserts("productos", ["producto_id", "nombre", "categoria_id", "precio_lista", "coste_unitario", "activo"], productos))
    f.write(inserts("clientes", ["cliente_id", "fecha_alta", "anio_nacimiento", "genero", "provincia_id", "canal_id"], clientes))
    f.write(inserts("campanas", ["campana_id", "nombre", "canal_id", "fecha_inicio", "fecha_fin", "descuento_pct", "inversion"],
                    [c[:7] for c in campanas]))
    f.write(inserts("pedidos", ["pedido_id", "cliente_id", "fecha_pedido", "dispositivo", "metodo_pago", "estado",
                                "campana_id", "gastos_envio", "fecha_envio", "fecha_entrega"], pedidos))
    f.write(inserts("lineas_pedido", ["pedido_id", "linea", "producto_id", "cantidad", "precio_unitario", "descuento_pct"], lineas))
    f.write(inserts("devoluciones", ["pedido_id", "linea", "fecha_devolucion", "cantidad_devuelta", "motivo", "importe_reembolsado"],
                    devoluciones))
    f.write("SET foreign_key_checks = 1;\nSET unique_checks = 1;\nCOMMIT;\nSET autocommit = 1;\n")

print(f"Clientes: {len(clientes):,} | Productos: {len(productos)} | Campañas: {len(campanas)}")
print(f"Pedidos: {len(pedidos):,} | Líneas: {len(lineas):,} | Devoluciones: {len(devoluciones):,}")
print(f"Archivo: {SALIDA} ({SALIDA.stat().st_size / 1e6:.1f} MB)")
