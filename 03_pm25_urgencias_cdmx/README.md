# PM2.5 y urgencias respiratorias en hospitales públicos de la Ciudad de México, 2012–2024

**¿Los días con más contaminación por partículas finas (PM2.5) aumentan las visitas a urgencias por enfermedades respiratorias?**

Este repositorio contiene el análisis cuantitativo de la tesis de Maestría en Políticas Públicas (Escuela de Gobierno y Transformación Pública, Tecnológico de Monterrey) de Marco Antonio Amador Díaz. Une 13 años de registros de urgencias de la Secretaría de Salud con las redes de monitoreo atmosférico y meteorológico de la CDMX en un panel hospital-día, y estima la relación con modelos Poisson con efectos fijos.

> *English summary:* Hospital-day panel (2012–2024) linking respiratory emergency visits in Mexico City public hospitals (DGIS) to PM2.5 and weather from the city's monitoring networks (SIMAT). Poisson pseudo-maximum likelihood with hospital, year-by-month and day-of-week fixed effects and two-way clustered standard errors.

---

## Resultados principales

Cambio % en urgencias respiratorias diarias por cada **+10 µg/m³** de PM2.5 (promedio de 5 días):

| Especificación | Total | Niños < 5 años | Adultos > 65 años |
|---|---|---|---|
| **Principal** (31 hospitales, sin COVID) | 1.63 [−0.63, 3.95] | 1.51 [−0.97, 4.06] | 2.73 [−2.64, 8.40] |
| R1: panel balanceado | 1.56 [−0.87, 4.05] | 1.46 [−1.21, 4.20] | 4.50 [−1.18, 10.50] |
| R2: incluye 2020–2021 | 1.57 [−0.70, 3.89] | 1.51 [−0.99, 4.08] | 2.59 [−2.94, 8.43] |
| R3: solo 2015–2023 | 1.35 [−0.82, 3.56] | 1.21 [−1.17, 3.65] | 2.76 [−1.85, 7.59] |
| R4: EF mes + año (menos exigente) | **2.95 [1.08, 4.86]** | 1.83 [−0.08, 3.77] | 4.54 [−0.19, 9.50] |

IC 95% entre corchetes. En negritas, la única estimación significativa después de la corrección de Holm.

![Efecto de PM2.5 sobre urgencias respiratorias](output/figuras/06_efecto_pm25_poisson.png)

**Lectura.** Las asociaciones son positivas en todos los grupos y especificaciones (entre 1% y 3% por cada 10 µg/m³ en la especificación principal), pero con efectos fijos de año × mes ninguna se distingue de cero. Solo con efectos fijos menos exigentes (R4), que dejan entrar variación entre meses del mismo año, el efecto sobre el total es significativo. Esa variación puede reflejar choques estacionales —por ejemplo, temporadas de influenza que coinciden con la época seca de mayor contaminación— y no necesariamente un efecto del PM2.5. Con 31 hospitales y 11 años de datos, la precisión alcanza para descartar efectos mayores a ~4% en el total, pero no para distinguir de cero efectos pequeños, de 1%–2%.

## Datos

| Fuente | Qué aporta | Periodo |
|---|---|---|
| DGIS, Secretaría de Salud — Subsistema de urgencias | Registros de urgencias con diagnóstico (CIE-10), edad y hospital (CLUES) | 2012–2026 |
| SIMAT — Red Automática de Monitoreo Atmosférico (RAMA) | PM2.5 horario por estación (13 estaciones en 2012; 17–21 desde 2015) | 2012–2024 |
| SIMAT — Red de Meteorología y Radiación Solar (REDMET) | Temperatura y humedad relativa horarias | 2012–2024 |
| DGIS — Catálogo CLUES | Ubicación de los hospitales | jun-2026 |

Se incluyen en `data/procesado/` los conteos agregados por hospital y día y la meteorología diaria por estación, suficientes para reproducir el modelo. Las bases originales (~15 GB, con registros individuales) no se suben; `data/raw/LEEME.md` explica cómo obtenerlas.

## Decisiones metodológicas clave

1. **Edad homologada.** La variable `CVEEDAD` indica la unidad de la edad y su catálogo cambia en 2020 (el código 3 significa *años* hasta 2019 y *días* desde 2020). Además, la edad no especificada se registra como 999. Ignorarlo cuenta esos registros como mayores de 65 y omite a los bebés registrados en meses: en 2022–2024, el grupo de > 65 años se sobrestima 45% y el de < 5 años se subestima 23% (`output/diagnosticos/diag_correccion_edad_2022_2024.csv`).
2. **Clave de hospital estable.** Las unidades que pasaron a IMSS-Bienestar cambiaron de CLUES (DFSSA → DFIMB); se unen con el catálogo CLUES (mismo nombre, mismo municipio y a menos de 500 m).
3. **Selección de hospitales.** Entran los hospitales con registros en al menos 70% de los días de su periodo activo; el panel balanceado (≥ 40% de días en cada año) es prueba de robustez.
4. **COVID-19.** Se excluye de marzo de 2020 a diciembre de 2021: las urgencias respiratorias cayeron ~80% por reconversión hospitalaria y por el registro de casos con códigos U07, no por cambios en la calidad del aire.
5. **Exposición.** Promedio de 24 h solo con ≥ 18 horas válidas (criterio de la NOM-025-SSA1); estación más cercana con dato o, si no hay, interpolación inversa a la distancia con las 3 más cercanas.
6. **Efectos fijos de año × mes**, para que el efecto se identifique con la variación día a día dentro de cada mes.

El detalle formal está en [`docs/modelo.md`](docs/modelo.md).

## Estructura

```
├── R/
│   ├── config.R                           rutas y parámetros comunes
│   ├── 00_diagnostico_formatos_urgencias.R  (opcional) revisa formatos de la DGIS
│   ├── 01_urgencias_extraer_armonizar.R   filtra CDMX + J00–J99 y homologa 2012–2026
│   ├── 02_urgencias_edad_conteos.R        edad homologada y conteos hospital-día
│   ├── 03_descargar_aire.R                descarga RAMA y REDMET
│   ├── 04_meteorologia_diaria.R           temperatura y humedad diarias por estación
│   ├── 05_panel_hospital_dia.R            exposición, selección de hospitales, panel
│   ├── 06_modelo_poisson.R                PPML, robustez, Holm/BH y gráfica
│   └── run_all.R
├── data/
│   ├── catalogos/      CLUES y estaciones del SIMAT
│   ├── procesado/      conteos hospital-día y meteorología diaria (agregados)
│   ├── raw/            bases originales (no incluidas)
│   └── intermedio/     archivos regenerables (no incluidos)
├── output/
│   ├── figuras/
│   ├── tablas/
│   └── diagnosticos/
└── docs/modelo.md
```

## Cómo reproducir

Requiere R ≥ 4.2 y los paquetes `data.table`, `fixest`, `ggplot2`, `readr`, `readxl`, `R.utils` (para leer `.csv.gz`) y `here`.

```r
install.packages(c("data.table", "fixest", "ggplot2", "readr", "readxl", "R.utils", "here"))
source("R/run_all.R")   # baja PM2.5, arma el panel y estima (≈ 1 minuto + descarga)
```

Para reconstruir los datos procesados desde las bases originales, coloca los archivos según `data/raw/LEEME.md` y cambia `desde_crudos <- TRUE` en `R/run_all.R` (≈ 1 hora).

## Limitaciones

- No se controla por otros contaminantes (O₃, NO₂, CO) que se mueven junto con el PM2.5.
- La exposición se asigna por ubicación del hospital, no por domicilio del paciente.
- La red de monitoreo era más pequeña en 2012–2014, y la cobertura de temperatura en 2024 es de ~50%; R3 excluye esos años.
- La serie termina en 2024 porque REDMET no había publicado archivos anuales posteriores.

## Cita

Amador Díaz, M. A. (2026). *PM2.5 y urgencias respiratorias en hospitales públicos de la Ciudad de México, 2012–2024* [código y datos]. GitHub.

## Licencia

Código bajo licencia MIT. Los datos provienen de fuentes públicas de la Secretaría de Salud y del Gobierno de la Ciudad de México y se rigen por sus propios términos.
