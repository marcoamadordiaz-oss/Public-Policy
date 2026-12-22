# Especificación del modelo

## 1. Unidad de observación

Hospital $h$ en el día $t$. Para cada grupo $g \in \{\text{total}, <5, >65\}$:

$$y^{g}_{ht} = \text{urgencias con diagnóstico principal J00–J99 del grupo } g \text{ en el hospital } h \text{ el día } t$$

Panel no balanceado: cada hospital entra entre su primer y su último día con registros, con $y_{ht}=0$ en los días sin urgencias.

## 2. Exposición

**PM2.5 diario por estación** $s$, con las horas válidas $\mathcal{H}_{st}$:

$$PM_{st} = \frac{1}{|\mathcal{H}_{st}|}\sum_{k \in \mathcal{H}_{st}} PM_{s,k}, \qquad |\mathcal{H}_{st}| \ge 18$$

**Asignación al hospital.** Si la estación más cercana $s^*(h)$ que opera ese año tiene dato, se usa su valor; si no, se interpola (IDW) con las 3 estaciones más cercanas con dato, $\mathcal{S}_{ht}$:

$$PM_{ht} = \begin{cases} PM_{s^*(h),t} & \text{si existe} \\[4pt] \dfrac{\sum_{s \in \mathcal{S}_{ht}} w_{hs}\, PM_{st}}{\sum_{s \in \mathcal{S}_{ht}} w_{hs}}, \quad w_{hs} = d_{hs}^{-2} & \text{si no} \end{cases}$$

La temperatura $T_{ht}$ y la humedad $H_{ht}$ (REDMET) se asignan con la misma regla.

**Exposición acumulada de 5 días**, escalada por 10 µg/m³:

$$X_{ht} = \frac{1}{10}\cdot\frac{1}{5}\sum_{k=0}^{4} PM_{h,t-k}$$

## 3. Modelo

$$E\left[y^{g}_{ht} \mid \cdot\right] = \exp\!\Big(\beta^{g} X_{ht} + \gamma_1 T_{ht} + \gamma_2 H_{ht} + \alpha_h + \delta_{ym(t)} + \lambda_{d(t)}\Big)$$

| Término | Qué absorbe |
|---|---|
| $\alpha_h$ — hospital | tamaño, especialidad, ubicación, población atendida |
| $\delta_{ym(t)}$ — año × mes | estacionalidad propia de cada año, brotes de influenza, cambios administrativos o de registro comunes a todos los hospitales |
| $\lambda_{d(t)}$ — día de la semana | patrón semanal de atención |
| $\gamma_1 T,\ \gamma_2 H$ | clima del mismo día |

Con $\alpha_h + \delta_{ym}$, $\beta$ se identifica con la variación día a día dentro de cada mes y con las diferencias entre hospitales en su exposición relativa. La especificación R4 reemplaza $\delta_{ym}$ por $\delta_m + \tau_y$ (mes del año y año por separado).

## 4. Estimación

Pseudo-máxima verosimilitud Poisson (PPML) con efectos fijos (`fixest::fepois`):

$$\max \sum_{h,t}\big[\,y_{ht}\ln\mu_{ht} - \mu_{ht}\,\big]$$

Es consistente si la media condicional está bien especificada, aunque los datos no sean Poisson (Gourieroux, Monfort y Trognon, 1984; Wooldridge, 1999): la sobredispersión afecta solo los errores estándar. Los efectos fijos no generan sesgo de parámetros incidentales en el Poisson. Hospitales o celdas año × mes con solo ceros se eliminan porque no aportan información sobre $\beta$.

**Errores estándar** agrupados en dos dimensiones (Cameron, Gelbach y Miller, 2011):

$$\hat V = \hat V_{\text{hospital}} + \hat V_{\text{fecha}} - \hat V_{\text{hospital}\cap\text{fecha}}$$

El agrupamiento por fecha es clave porque el PM2.5 es casi común a toda la ciudad cada día.

## 5. Interpretación

$$IRR = e^{\beta^{g}}, \qquad \%\Delta = 100\,(e^{\beta^{g}}-1), \qquad \Delta y^{g} \approx \bar y^{g}\,(e^{\beta^{g}}-1)$$

$\beta$ es el cambio proporcional en urgencias esperadas por cada 10 µg/m³ adicionales de PM2.5 promedio en los últimos 5 días. Los intervalos se calculan en la escala de $\beta$ y se transforman.

## 6. Muestras y pruebas múltiples

| Especificación | Hospitales | Días |
|---|---|---|
| Principal | ≥ 70% de días con registro dentro de su periodo activo | 2012–2024 sin mar-2020 a dic-2021 |
| R1 | ≥ 40% de días con registro en cada año | igual que principal |
| R2 | principal | 2012–2024 completo |
| R3 | principal | 2015–2023 sin COVID |
| R4 | principal, con EF mes + año | igual que principal |

Para los subgrupos se exige además ≥ 5% de días con al menos una urgencia del grupo. Dentro de cada especificación, los tres valores p (total, < 5, > 65) se ajustan con Holm y con Benjamini-Hochberg.

## 7. Limitación para la lectura causal

$\beta$ es causal solo si, dentro del mismo mes y hospital y dado el clima, ningún otro factor diario mueve a la vez el PM2.5 y las urgencias. El principal candidato son otros contaminantes ($O_3$, $NO_2$, $CO$), que no se controlan en esta versión.
