# Desigualdad en la deficiencia de hierro infantil en México, 2024

**Pregunta.** ¿Qué tan desigual es la deficiencia de hierro en niñas y niños de 1 a 11 años según nivel socioeconómico y territorio, y cuánto cambia la respuesta según cómo se mida?

El cuaderno [desigualdad_hierro.ipynb](desigualdad_hierro.ipynb) recorre el estudio paso a paso: combina el texto que explica cada decisión con el código en R, las tablas y las gráficas. GitHub lo muestra completo al abrirlo. Los resultados son asociaciones, no efectos causales.

## Resultados
- La prevalencia va de 22% a 28% según cómo se trate la inflamación.
- La deficiencia no se concentra en los hogares ni en los municipios más pobres.
- Solo la edad mantiene una asociación clara: es más frecuente de 1 a 4 años.
- Focalizar por pobreza dejaría fuera a cerca de dos de cada tres casos.

![Desigualdad por definición](img/desigualdad_pendiente.png)

## Datos
- ENSANUT Continua 2024: 1,226 niñas y niños en la submuestra de micronutrimentos, 1,212 con ferritina. [Descarga](https://ensanut.insp.mx/encuestas/ensanutcontinua2024/descargas.php).
- Censo 2020 (INEGI): índice propio de privación municipal con ocho carencias. No es el índice de marginación de CONAPO.

## Método
- Deficiencia: ferritina menor a 12 µg/L (1 a 4 años) o a 15 µg/L (5 a 11 años), con cuatro maneras de tratar la inflamación (PCR mayor a 5 mg/L).
- Diseño muestral: ponderador `ponde_micro_1a11`, estrato `est_sel` y conglomerado `upm`.
- Desigualdad: índice de la pendiente, es decir, la diferencia de prevalencia entre los dos extremos de la distribución, ajustada por edad y sexo.
- Modelos: razones de prevalencia (Poisson) con determinantes estructurales y luego intermedios, según el marco de la OMS (Solar e Irwin, 2010).

## Limitaciones
- **Precisión:** con esta muestra solo se detectarían con 80% de potencia diferencias de unos 16 a 21 puntos entre extremos. No encontrar una diferencia no prueba que no exista.
- Es una encuesta transversal: no permite hablar de causas.
- No hay glucoproteína ácida, así que el ajuste por inflamación usa solo PCR.
- El receptor de transferrina no se usa: la etiqueta dice mg/L, pero los valores parecen estar en nmol/L.
- La submuestra no incluye niños de Sinaloa y no es representativa por estado ni municipio.

## Reproducir
Coloca las bases en `data/raw/` con los nombres que indica cada script y ejecuta desde esta carpeta:
```
Rscript R/00_privacion_municipal.R
Rscript R/01_preparar_datos.R
Rscript R/02_desigualdad.R
```
Después se puede abrir el cuaderno con el kernel de R.

Paquetes de R: haven, dplyr, tidyr, survey, ggplot2, IRkernel.
