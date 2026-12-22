"""Descarga las fuentes oficiales y construye los archivos de data/.

Uso:  python 01_preparar_datos.py
Los originales se guardan en data/raw/ (no se suben al repositorio).
"""
import html
import re
import urllib.request
import zipfile
from pathlib import Path

import geopandas as gpd
import numpy as np
import pandas as pd
import rasterio
from rasterio.windows import from_bounds
from rasterstats import zonal_stats

DATA = Path(__file__).parent / "data"
RAW = DATA / "raw"
RAW.mkdir(parents=True, exist_ok=True)

DOF = "https://dof.gob.mx/nota_detalle_popup.php?codigo=5600849"
CUENCAS = ("https://idefor.cnf.gob.mx/layers/download/"
           "geonode%3Acuencas_disp2020_ll/ESRI%20Shapefile")
POBLACION = ("https://data.worldpop.org/GIS/Population/Global_2000_2020_1km/"
             "2020/MEX/mex_ppp_2020_1km_Aggregated.tif")
WORLDCLIM = ("/vsizip/vsicurl/https://geodata.ucdavis.edu/climate/worldclim/"
             "2_1/base/wc2.1_2.5m_bio.zip/wc2.1_2.5m_bio_{}.tif")
CLIMA = {1: "temperatura_c", 12: "precipitacion_mm", 15: "estacionalidad_lluvia"}


def descargar(url, destino):
    if not destino.exists():
        print("Descargando", destino.name)
        urllib.request.urlretrieve(url, destino)
    return destino


def recortar_clima(numero):
    """Lee solo la ventana de México del ráster mundial de WorldClim."""
    destino = RAW / f"bio{numero}.tif"
    if not destino.exists():
        print("Descargando", destino.name)
        with rasterio.open(WORLDCLIM.format(numero)) as src:
            w = from_bounds(-119, 13, -85, 34, src.transform)
            w = w.round_offsets().round_lengths()
            datos = src.read(1, window=w)
            perfil = dict(driver="GTiff", count=1, dtype=datos.dtype,
                          height=datos.shape[0], width=datos.shape[1],
                          crs=src.crs, transform=src.window_transform(w),
                          nodata=src.nodata, compress="deflate")
        with rasterio.open(destino, "w", **perfil) as dst:
            dst.write(datos, 1)
    return destino


def limpiar(celda):
    return re.sub(r"\s+", " ", html.unescape(re.sub("<[^>]+>", "", celda))).strip()


def leer_balance_dof(ruta):
    """Extrae los cuadros de balance por cuenca del acuerdo del DOF.

    La región 24 (Bravo-Conchos) usa otro cuadro, agrupado por subregión y sin
    los componentes del balance, por lo que no aparece en este archivo.
    """
    texto = ruta.read_bytes().decode("utf-8", "replace")
    columnas = ("clave nombre Cp Ar Uc_a Uc_b Uc_c R Im Ex Ev Av Ab Rxy "
                "Ab_menos_Rxy D clasificacion").split()
    filas = []
    for tr in re.findall(r"<tr.*?</tr>", texto, re.S | re.I):
        celdas = [limpiar(c) for c in re.findall(r"<td.*?</td>", tr, re.S | re.I)]
        if len(celdas) == len(columnas) and re.fullmatch(r"\d{3,4}", celdas[0]):
            filas.append(celdas)
    df = pd.DataFrame(filas, columns=columnas)
    for c in columnas[2:16]:
        df[c] = pd.to_numeric(df[c].str.replace(r"[,\s]", "", regex=True))
    df["clave"] = df["clave"].astype(int)
    df["nombre"] = df["nombre"].str.split(":").str[0]
    df["clasificacion"] = df["clasificacion"].str.replace(" ", "")
    return df


def main():
    balance = leer_balance_dof(descargar(DOF, RAW / "dof_2020.html"))
    assert len(balance) == 720 and balance["clave"].is_unique
    balance.to_csv(DATA / "balance_dof_2020.csv", index=False)

    with zipfile.ZipFile(descargar(CUENCAS, RAW / "cuencas.zip")) as z:
        z.extractall(RAW / "cuencas")
    shp = next((RAW / "cuencas").glob("*.shp"))
    g = gpd.read_file(shp, encoding="utf8")
    assert len(g) == 757 and g["id_cuenca"].is_unique
    g["clave"] = g["id_cuenca"].astype(int)
    g["region"] = g["clave"] // 100
    g["sin_disponibilidad"] = (g["clasif"] == "Sin disponibilidad").astype(int)
    g["area_km2"] = g["Shape_area"] / 1e6
    g["geometry"] = g.make_valid()

    for numero, nombre in CLIMA.items():
        z = zonal_stats(g, recortar_clima(numero), stats="mean", all_touched=True)
        g[nombre] = [r["mean"] for r in z]
    z = zonal_stats(g, descargar(POBLACION, RAW / "poblacion.tif"), stats="sum")
    g["poblacion"] = [r["sum"] or 0 for r in z]
    g["densidad_hab_km2"] = g["poblacion"] / g["area_km2"]

    g = g.rename(columns={"nom_cuenca": "nombre", "vol_disp": "D_hm3"})
    cols = ["clave", "nombre", "region", "D_hm3", "sin_disponibilidad", "area_km2",
            *CLIMA.values(), "poblacion", "densidad_hab_km2"]
    assert g[cols].notna().all().all()
    g[cols].sort_values("clave").round(4).to_csv(DATA / "cuencas_2020.csv", index=False)

    mapa = g[["clave", "geometry"]].sort_values("clave").copy()
    mapa["geometry"] = mapa.simplify(0.01)
    mapa.to_file(DATA / "cuencas_simplificadas.geojson", driver="GeoJSON",
                 COORDINATE_PRECISION=3)
    print("Listo:", len(balance), "balances y", len(g), "cuencas")


if __name__ == "__main__":
    main()
