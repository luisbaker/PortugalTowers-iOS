# Ícones do mapa para o site

Os mesmos ícones do mapa da app iPhone, em SVG, para usar em portugaltowers.eu.

![Pré-visualização](preview.png)

- `towerPin(operadores)`: antena com o anel na cor do operador, dividido nas antenas partilhadas.
- `towerPinWithSectors(operadores, setores)`: antena com os setores de `/api/setores` num só marcador.
- `clusterPin({ MEO: 120, NOS: 80 })`: bolha com o número de antenas.
- `dotPin(operadores)`: ponto pequeno para o mapa a meia distância.
- `sectorsGeoJSON(setores)` e `SECTOR_LAYERS("fonte")`: setores como camada MapLibre.

Para usar, carrega o script, que define `window.PTIcons`:

```html
<script src="portugaltowers-icons.js"></script>
<script>
  const el = document.createElement("div");
  el.innerHTML = PTIcons.towerPin(["MEO", "NOS"]);
  new maplibregl.Marker({ element: el }).setLngLat([-9.1427, 38.7369]).addTo(map);
</script>
```

Para ver todos os ícones, abre `demo.html` através de um servidor local.
