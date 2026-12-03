// =============================================================================
// TagUI Open-Source RPA Script (Opción 2B - Descarga Masiva de Resultados Winsislab)
// Proyecto: Laboratorio Clínico Automatizado M.P.R.
// Propósito:
//   Lee un archivo CSV con la lista de consecutivos pendientes (o rango del día),
//   consulta cada consecutivo en el sistema de escritorio Winsislab (Sede Principal)
//   y guarda el PDF de resultados directamente en la carpeta local sincronizada con
//   Google Drive (/01_Bandeja_Entrada/Resultados_Winsislab/), sin necesidad de que
//   un funcionario descargue y renombre manualmente uno por uno con "-1.pdf".
//
// Ejecución:
//   tagui winsislab_rpa_tagui.tag -nobrowser
// =============================================================================

echo "Iniciando descarga automatizada de resultados desde Winsislab..."

// Carpeta local sincronizada con Google Drive for Desktop
drive_results_folder = "G:\Mi unidad\Laboratorio_MPR_Facturacion\01_Bandeja_Entrada\Resultados_Winsislab"

// Cargar listado de consecutivos generados en la Sede Principal
load consecutivos_pendientes.csv to lista_consecutivos

echo "Total de consecutivos a procesar: " + lista_consecutivos.length

for i from 1 to lista_consecutivos.length
    consecutivo = lista_consecutivos[i].trim()
    if consecutivo is ""
        continue

    echo "Procesando Consecutivo Winsislab [" + i + "/" + lista_consecutivos.length + "]: " + consecutivo

    // 1. Enfocar el campo 'Código Pte.' en Winsislab mediante reconocimiento visual (SikuliX)
    click img/winsislab_campo_codigo_pte.png
    wait 0.5

    // 2. Limpiar campo, digitar el consecutivo y consultar
    keyboard [ctrl]a[clear]
    keyboard `consecutivo`[enter]
    wait 1.5

    // 3. Presionar F7 (Imp. Documentos / Resultados) o el botón de exportación PDF en Winsislab
    keyboard [f7]
    wait 2.0

    // 4. Guardar el PDF en la carpeta sincronizada con Google Drive
    //    (Nota: El pipeline de n8n + Gemini lee el contenido del PDF, por lo que
    //     incluso el nombre con sufijo -1.pdf se asigna automáticamente aquí)
    ruta_archivo = drive_results_folder + "\" + consecutivo + "-1.pdf"
    keyboard `ruta_archivo`[enter]
    wait 1.5

    echo "Resultado guardado en Google Drive: " + ruta_archivo

echo "Lote finalizado exitosamente. n8n procesará la conciliación y unificación automáticamente."
