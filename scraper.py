from playwright.sync_api import sync_playwright
import sys
import os
import signal
import atexit
import json

def cleanup_browser(browser=None, playwright=None):
    """Limpieza silenciosa - sin prints"""
    try:
        if browser:
            browser.close()
        if playwright:
            playwright.stop()
    except:
        pass  # Silenciar errores de limpieza

# Manejar señales silenciosamente
signal.signal(signal.SIGTERM, lambda s, f: cleanup_browser() or sys.exit(1))
signal.signal(signal.SIGINT, lambda s, f: cleanup_browser() or sys.exit(1))

# Obtener parámetros
dni = os.environ.get('DNI')
sexo = os.environ.get('SEXO')
output_path = os.environ.get('OUTPUT_PATH')

# Validar inputs
if not all([dni, sexo, output_path]):
    print(json.dumps({
        "success": False, 
        "error": "Faltan parámetros: DNI, SEXO, OUTPUT_PATH"
    }))
    sys.exit(1)

# Forzar salida JSON incluso en errores inesperados
try:
    sexo = sexo.upper()
    nombre_resultado = ""
    browser = None
    p = None

    os.makedirs(os.path.dirname(output_path), exist_ok=True)

    p = sync_playwright().start()
    browser = p.chromium.launch(
        headless=True, 
        args=[
            "--disable-http2",
            "--no-sandbox",
            "--disable-dev-shm-usage",
            "--disable-gpu",
            "--disable-web-security"
        ]
    )
    atexit.register(cleanup_browser, browser, p)

    page = browser.new_page()
    page.set_default_timeout(30000)
    
    # Login
    page.goto("https://acceso.seven.com.ar")
    page.fill("input[name='txtID']", "a2210")
    page.fill("input[name='txtPWD']", "lola530")
    page.click("input[type='submit']")
    page.wait_for_timeout(2000)

    # Navegar a formulario
    menu_frame = next((f for f in page.frames if "adherente7.htm" in f.url), None)
    if not menu_frame:
        raise Exception("Frame de menú no encontrado")

    menu_frame.click("a[href*='infdetalladofisadh.asp']")
    page.wait_for_timeout(2000)

    # Rellenar formulario
    form_frame = next((f for f in page.frames if "infdetalladofisadh.asp" in f.url), None)
    if not form_frame:
        raise Exception("Frame del formulario no encontrado")

    form_frame.fill("input[name='Documento']", dni)
    form_frame.check(f"input[name='sexo'][value='{sexo}']")
    form_frame.click("#submit2")
    page.wait_for_timeout(5000)

    # Extraer nombre
    try:
        nombre_element = form_frame.locator("p.card-text").locator("b", has_text="Nombre-Apellido:")
        if nombre_element.count() > 0:
            raw = nombre_element.evaluate_handle("b => b.parentNode.textContent")
            texto = raw.json_value().strip().replace("Nombre-Apellido:", "").strip()
            nombre_resultado = texto.split("Documento")[0].strip()
    except:
        nombre_resultado = ""

    # Generar PDF
    html_contenido = form_frame.content()
    nueva_pagina = browser.new_page()
    nueva_pagina.set_content(html_contenido)
    nueva_pagina.wait_for_load_state("load")
    
    nueva_pagina.pdf(path=output_path, format="A4", print_background=True)
    nueva_pagina.close()

    # ✅ SALIDA JSON LIMPIA
    print(json.dumps({
        "success": True,
        "nombre": nombre_resultado,
        "pdf_path": output_path
    }))

except Exception as e:
    # ✅ SALIDA JSON LIMPIA incluso en errores
    print(json.dumps({
        "success": False,
        "error": str(e)
    }))

finally:
    cleanup_browser(browser, p)
