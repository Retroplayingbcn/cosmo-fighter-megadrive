#!/usr/bin/env python3
"""Crea CosmoFighter_MD_v1.0.1.bin a partir de tu propio sonicfgt.zip (set World de MAME).

Uso:  python crear_rom.py sonicfgt.zip
Necesita Python 3 y numpy (pip install numpy).
"""
import hashlib, os, subprocess, sys, tempfile

SHA = '577c67dc890b1ea4d6fbbc3a5482d7892238d52a8aa1839dcaac02e6c2b9122d'
SALIDA = 'CosmoFighter_MD_v1.0.1.bin'
aqui = os.path.dirname(os.path.abspath(__file__))
tools = os.path.join(aqui, 'tools')
if not os.path.isdir(tools):          # dentro del repositorio, tools/ está un nivel más arriba
    tools = os.path.join(aqui, '..', 'tools')


def paso(script, *args):
    r = subprocess.run([sys.executable, os.path.join(tools, script), *args], capture_output=True, text=True)
    if r.returncode:
        sys.exit('Error en %s:\n%s%s\nComprueba que tu sonicfgt.zip es el set World de MAME.' % (script, r.stdout, r.stderr))


if len(sys.argv) != 2:
    sys.exit(__doc__)
if not os.path.exists(sys.argv[1]):
    sys.exit('No encuentro el archivo: ' + sys.argv[1])
try:
    import numpy  # noqa: F401  (lo usa la conversión de las voces)
except ImportError:
    sys.exit('Falta numpy. Instálalo con:  python -m pip install numpy')

with tempfile.TemporaryDirectory() as t:
    rom = os.path.join(t, 'rom.bin')
    paso('rebuild_rom.py', os.path.abspath(sys.argv[1]), t)
    paso('apply_ips.py', os.path.join(t, 'sonicfgt_68k.bin'), os.path.join(aqui, 'CosmoFighter_MD_v1.0.1.ips'), rom)
    paso('add_voices.py', t, rom)
    datos = open(rom, 'rb').read()
if hashlib.sha256(datos).hexdigest() != SHA:
    sys.exit('El resultado no coincide con la v1.0.1. No se ha guardado nada.')
with open(SALIDA, 'wb') as f:
    f.write(datos)
print('Listo: %s (comprobado, es la v1.0.1)' % SALIDA)
