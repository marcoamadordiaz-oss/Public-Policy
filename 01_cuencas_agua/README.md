# ¿Qué cuencas de México corren más riesgo de quedarse sin agua disponible?

## Descripción
Clasificación de las 757 cuencas hidrológicas de México según su disponibilidad oficial de agua superficial en 2020, con variables externas al balance hídrico: clima, población y tamaño de la cuenca.

## Pregunta de investigación
¿Cuánto permiten anticipar el clima y la población que una cuenca esté sin disponibilidad de agua, y qué cuencas se apartan de lo esperado?

El análisis es predictivo, no causal.

## Por qué cambió este proyecto
La primera versión explicaba la disponibilidad (`D`) con `Ab`, interpretado como volumen concesionado. Según CONAGUA, `Ab` es el escurrimiento de la cuenca hacia aguas abajo y la disponibilidad se calcula como `D = Ab − Rxy`. La fórmula se cumple en las 720 cuencas con balance desglosado, así que aquella regresión recuperaba en gran parte una identidad contable. Además, esas 720 cuencas no incluyen las 37 de la región 24 (Bravo-Conchos), todas sin disponibilidad.

## Datos
| Fuente | Uso |
|---|---|
| [DOF, 21 de septiembre de 2020](https://dof.gob.mx/nota_detalle_popup.php?codigo=5600849) | Balance hídrico de 720 cuencas (CONAGUA) |
| [Cuencas y disponibilidad 2020, CONAGUA vía IDEFOR](https://idefor.cnf.gob.mx/layers/geonode:cuencas_disp2020_ll) | Polígonos y clasificación de 757 cuencas |
| [WorldClim 2.1](https://geodata.ucdavis.edu/climate/worldclim/2_1/base/) | Precipitación, temperatura y estacionalidad de la lluvia, promedio 1970-2000 |
| [WorldPop 2020](https://data.worldpop.org/GIS/Population/Global_2000_2020_1km/2020/MEX/) | Población por km² |

IDEFOR publica su capa con licencia CC BY-NC-SA 2.5 MX.

## Método
1. Comprobación de la identidad contable con los datos del DOF.
2. Regresión logística con errores agrupados por región hidrológica.
3. Comparación de modelos logísticos y bosque aleatorio con dos validaciones: particiones al azar y por región completa, 20 repeticiones cada una.
4. Sensibilidad sin la región 24.
5. Lista de cuencas que se apartan de lo esperado, con predicciones de modelos que no vieron su región.

## Resultados principales
- **104 de 757 cuencas (13.7%) están sin disponibilidad**, concentradas en 11 de 37 regiones.
- **La densidad de población es la asociación más estable.** Una desviación estándar más se asocia con 1.8 veces los momios de estar sin disponibilidad (IC 95%: 1.1 a 2.9), y con 2.1 veces sin la región 24.
- **La validación al azar exagera el desempeño.** El AUC del bosque aleatorio baja de 0.88 a 0.74 cuando debe predecir regiones que no ha visto. Solo con clima, el modelo logístico llega a 0.59.
- **El clima, la población y el área no bastan.** Varias cuencas del Balsas, como Río Medio Balsas (−2,428 hm³) y Río Tacámbaro (−241 hm³), están sin disponibilidad aunque el modelo esperaba riesgo bajo.

![Validación](img/validacion.png)
![Mapa de riesgo](img/mapa_riesgo.png)

## Limitaciones
- Sin la región 24, el AUC por región es 0.71 y el error de las probabilidades (Brier, 0.084) no mejora al de usar la proporción promedio. Las probabilidades sirven para ordenar cuencas, no como riesgo exacto.
- Faltan riego, presas, trasvases y compromisos aguas abajo, que pueden explicar parte de las diferencias.
- La clasificación también refleja reglas administrativas. En la región 24 se asigna en buena parte por subregión, conforme al Tratado de Aguas de 1944, y 25 de sus 37 cuencas aparecen con disponibilidad de 0.
- En cuencas compartidas con otros países solo se mide el clima y la población del lado mexicano.
- Es un corte transversal de 2020 y solo considera agua superficial.

## Reproducir
```bash
pip install -r requirements.txt
python 01_preparar_datos.py          # opcional: data/ ya incluye los archivos procesados
jupyter notebook riesgo_disponibilidad_cuencas.ipynb
```
