# Gasto en Salud y Mortalidad Infantil
### Análisis de panel cross-country — Banco Mundial (2000–2023)

¿Los países que invierten más en salud presentan menores tasas de mortalidad infantil? Este proyecto estima la relación entre gasto en salud per cápita y mortalidad infantil usando un panel de 189 países entre 2000 y 2023, controlando por nivel de ingreso y educación.

---

## Pregunta de investigación

> **¿El gasto en salud per cápita reduce la mortalidad infantil, controlando por PIB per cápita y cobertura educativa?**

---

## Datos

Todos los datos provienen del **World Bank — World Development Indicators (WDI)** y se descargan manualmente desde [data.worldbank.org](https://data.worldbank.org).

| Variable | Indicador WDI | Rol |
|---|---|---|
| Mortalidad infantil (por 1,000 nacidos vivos) | `SP.DYN.IMRT.IN` | Dependiente |
| Gasto en salud per cápita (USD corriente) | `SH.XPD.CHEX.PC.CD` | Principal |
| PIB per cápita (USD constante 2015) | `NY.GDP.PCAP.KD` | Control |
| Matrícula en educación secundaria (% bruto) | `SE.SEC.ENRR` | Control |

**Muestra final:** 3,277 observaciones — 189 países, 2000–2023  
**Exclusiones:** Agregados regionales del Banco Mundial (e.g. "World", "High income", "Latin America & Caribbean")

---

## Metodología

### Transformación logarítmica
Mortalidad infantil, gasto en salud y PIB per cápita presentan sesgo positivo severo. Se aplica transformación logarítmica a las tres variables, lo que además permite interpretar los coeficientes como **elasticidades** (modelo log-log). La matrícula secundaria se mantiene en niveles.

### Modelos estimados

| Modelo | Especificación | Errores estándar |
|---|---|---|
| M1 — OLS Cross-section | Promedio por país, sin efectos fijos | HC3 |
| M2 — Panel FE sin controles | Efectos de país + año | Clusterizados por país |
| M3 — Panel FE con controles | Efectos de país + año + PIB + escolaridad | Clusterizados por país |

La progresión de M1 a M3 permite evaluar si el coeficiente de gasto en salud es robusto a la introducción de efectos fijos y controles adicionales.

### Multicolinealidad
El gasto en salud y el PIB per cápita tienen una correlación de r = 0.953 y VIFs ~ 11, lo que refleja que los países ricos gastan más en salud casi por definición. Esta limitación se documenta como conocida: la multicolinealidad no sesga los coeficientes, solo infla sus errores estándar. Los efectos fijos de país reducen parte de esta correlación al explotar variación *within*.

---

## Resultados principales

| Modelo | β gasto en salud | p-valor | IC 95% |
|---|---|---|---|
| OLS Cross-section | -0.392 | < 0.001 | [-0.559, -0.226] |
| Panel FE sin controles | -0.222 | < 0.001 | [-0.282, -0.161] |
| Panel FE con controles | -0.130 | < 0.001 | [-0.197, -0.064] |

**Interpretación del coeficiente principal (M3):** un aumento de 1% en el gasto en salud per cápita se asocia con una reducción de 0.13% en la mortalidad infantil, controlando por PIB per cápita, matrícula secundaria, y efectos fijos de país y año.

El OLS cross-sectional sobreestima el efecto (-0.392) porque captura diferencias estructurales entre países ricos y pobres que van más allá del gasto en salud. Los efectos fijos aislan la variación *within* — qué ocurre con la mortalidad cuando un país aumenta su propio gasto — produciendo una estimación más conservadora y causalmente más creíble.

**México** se ubica cerca de la línea de tendencia en los tres scatters bivariados, lo que indica que su mortalidad infantil es consistente con su nivel de gasto en salud y desarrollo económico.

---

## Estructura del repositorio

```
├── salud_mortalidad_infantil.ipynb   # Notebook principal
├── README.md                         # Este archivo
└── data/                             # Archivos CSV (no incluidos en el repo)
    ├── Mortality rate infant.csv
    ├── Current health expenditure per capita.csv
    ├── GDP per capita.csv
    └── School enrollment secondary.csv
```

> Los archivos de datos no se incluyen en el repositorio. Descárgalos desde los enlaces de la sección **Datos** y colócalos en la carpeta `data/` antes de ejecutar el notebook. Actualiza las rutas en la celda de carga si es necesario.

---

## Requisitos

```
pandas
numpy
matplotlib
seaborn
statsmodels
linearmodels
stargazer
```

Instalación:
```bash
pip install linearmodels stargazer
```

---

## Limitaciones

- **Multicolinealidad** entre gasto en salud y PIB per cápita (r = 0.953). Los coeficientes individuales deben interpretarse con cautela; el efecto conjunto es robusto.
- **Causalidad:** los modelos de panel con efectos fijos son más creíbles que el OLS cross-sectional, pero no eliminan completamente el riesgo de endogeneidad. Una extensión natural sería una estrategia de variables instrumentales.
- **Cobertura de escolaridad:** la matrícula secundaria tiene 31.4% de nulos antes del merge, lo que reduce la muestra respecto a las otras variables.
- **Stargazer:** la librería no es compatible con modelos de `linearmodels`. La tabla comparativa usa OLS pooled como proxy visual; los coeficientes con efectos fijos y SE clusterizados están en las secciones de modelos de panel.

---
