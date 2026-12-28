"""Build the offline basemap from Natural Earth public-domain GeoJSON.

Usage: python3 Portable/map_data.py ne_50m_admin_0_countries.geojson ne_10m_lakes.geojson
Sources: https://github.com/nvkelso/natural-earth-vector/tree/master/geojson
"""
import json
import sys
from pathlib import Path


def ring_in_area(ring):
    west = min(point[0] for point in ring)
    east = max(point[0] for point in ring)
    north = max(point[1] for point in ring)
    south = min(point[1] for point in ring)
    return west < 86 and east > -15 and north > 2 and south < 55


def rings(path):
    result = []
    for feature in json.loads(path.read_text())['features']:
        geometry = feature['geometry']
        polygons = geometry['coordinates'] if geometry['type'] == 'MultiPolygon' else [geometry['coordinates']]
        for polygon in polygons:
            if not ring_in_area(polygon[0]):
                continue
            parts = []
            for ring in polygon:
                # The renderer uses an equirectangular view scaled around the Levant.
                coords = [(round(x * 82), round(-y * 100)) for x, y in ring]
                points = [xy for i, xy in enumerate(coords) if not i or xy != coords[i - 1]]
                if len(points) > 3:
                    parts.append('M' + ' '.join(f'{x},{y}' for x,y in points) + 'Z')
            if parts:
                result.append(''.join(parts))
    return result


if __name__ == '__main__':
    countries, lakes = (rings(Path(path)) for path in sys.argv[1:3])
    output = Path(__file__).resolve().parent / 'web/data/basemap.json'
    output.write_text(json.dumps([countries,lakes], separators=(',', ':')), encoding='utf8')
