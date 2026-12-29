#!/bin/bash

# Script para organizar fotos de iCloud por fecha de captura
# Organiza archivos desde /home/isaac/Downloads/iCloud Photos
# hacia /home/isaac/Downloads/NewPhotos/yyyymmdd/

# Colores para output
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

# Directorios
SOURCE_DIR="/home/isaac/Downloads/iCloud Photos"
DEST_DIR="/home/isaac/Downloads/NewPhotos"

echo -e "${BLUE}🚀 iCloud Photos Organizer${NC}"
echo "=================================================="

# Verificar si exiftool está instalado
if ! command -v exiftool &> /dev/null; then
    echo -e "${RED}❌ Error: exiftool no está instalado${NC}"
    echo -e "${YELLOW}Instalando exiftool...${NC}"
    sudo apt-get update
    sudo apt-get install -y libimage-exiftool-perl
    
    if ! command -v exiftool &> /dev/null; then
        echo -e "${RED}❌ Error: No se pudo instalar exiftool${NC}"
        exit 1
    fi
    echo -e "${GREEN}✅ exiftool instalado correctamente${NC}"
fi

# Verificar si el directorio fuente existe
if [ ! -d "$SOURCE_DIR" ]; then
    echo -e "${RED}❌ Error: Directorio fuente no encontrado: $SOURCE_DIR${NC}"
    exit 1
fi

# Crear directorio destino si no existe
mkdir -p "$DEST_DIR"

echo -e "${BLUE}📁 Procesando archivos desde: $SOURCE_DIR${NC}"
echo -e "${BLUE}📁 Destino: $DEST_DIR${NC}"
echo "=================================================="

# Contadores. Cada foto o vídeo del origen cae en una sola de estas categorías:
# copied + renamed + identical + undated + failed = source_images + source_videos
source_images=0
source_videos=0
copied_files=0
renamed_files=0
identical_files=0
undated_files=0
failed_files=0
# Archivos del origen que no se copian por su extensión, agrupados por extensión
unsupported_files=0
declare -A unsupported_exts=()

# Clasifica un archivo por su extensión: image | video | other
media_type() {
    case "${1,,}" in
        *.jpg|*.jpeg|*.png|*.heic|*.tiff|*.tif)
            echo "image" ;;
        *.mov|*.mp4|*.m4v|*.3gp|*.avi|*.mkv|*.webm|*.wmv|*.mpg)
            echo "video" ;;
        *)
            echo "other" ;;
    esac
}

# Función para obtener fecha de captura.
# Prueba los campos de fecha en orden de prioridad según el tipo de archivo y
# devuelve "yyyymmdd|fecha legible|campo usado" del primero con una fecha válida.
# Si ningún campo sirve, no devuelve nada.
get_capture_info() {
    local file="$1"
    local tags=()

    case "${file,,}" in
        *.jpg|*.jpeg|*.png|*.tiff|*.tif)
            tags=(DateTimeOriginal CreateDate)
            ;;
        *.heic)
            tags=(DateTimeOriginal CreationDate)
            ;;
        *.mov|*.mp4|*.m4v|*.3gp|*.avi|*.mkv|*.webm|*.wmv|*.mpg)
            tags=(CreationDate MediaCreateDate CreateDate TrackCreateDate DateTimeOriginal)
            ;;
    esac

    local tag value
    for tag in "${tags[@]}"; do
        # QuickTimeUTC: las fechas QuickTime (MOV/MP4/3GP) se guardan en UTC;
        # esto las convierte a hora local para no caer en el día equivocado
        value=$(exiftool -api QuickTimeUTC -s3 -"$tag" "$file" 2>/dev/null | head -n 1)
        # Descartar valores vacíos y fechas nulas: "0000:00:00 00:00:00" y sus
        # equivalentes ya convertidos (época QuickTime 1904, época Unix 1970)
        if [[ "$value" =~ ^([0-9]{4}):(0[1-9]|1[0-2]):(0[1-9]|[12][0-9]|3[01]) ]] \
            && (( 10#${BASH_REMATCH[1]} > 1970 )); then
            echo "${BASH_REMATCH[1]}${BASH_REMATCH[2]}${BASH_REMATCH[3]}|$value|$tag"
            return
        fi
    done
}

# Copia un archivo a un directorio sin sobrescribir nunca otro distinto.
# Si el nombre ya existe con otro contenido, añade un sufijo: IMG_0001_1.JPG,
# IMG_0001_2.JPG... Si el contenido es idéntico no lo vuelve a copiar, así
# reejecutar el script no genera duplicados.
# Deja la ruta final en COPY_DEST y el resultado en COPY_STATUS
# (copied | renamed | identical). Devuelve error si falla la copia.
copy_unique() {
    local file="$1" dir="$2"
    local name="${file##*/}"
    local base="${name%.*}" ext="${name##*.}"
    local n=0

    COPY_DEST="$dir/$name"
    COPY_STATUS="copied"
    while [ -e "$COPY_DEST" ]; do
        if cmp -s "$file" "$COPY_DEST"; then
            COPY_STATUS="identical"
            return 0
        fi
        n=$((n + 1))
        COPY_DEST="$dir/${base}_${n}.${ext}"
        COPY_STATUS="renamed"
    done

    # Si la copia falla, no dejar un archivo a medias en el destino
    if ! cp "$file" "$COPY_DEST"; then
        rm -f "$COPY_DEST"
        return 1
    fi
}

# Muestra el resultado de la última llamada a copy_unique
print_copy_result() {
    case "$COPY_STATUS" in
        identical) echo -e "   ${BLUE}⏭️  Ya existe una copia idéntica: $COPY_DEST${NC}" ;;
        renamed)   echo -e "   ${YELLOW}✅ Nombre repetido, copiado como: $COPY_DEST${NC}" ;;
        *)         echo -e "   ${GREEN}✅ Copiado a: $COPY_DEST${NC}" ;;
    esac
}

# Procesar cada archivo en el directorio fuente (recursivo, todos los subniveles)
while IFS= read -r -d '' file; do
    filename=$(basename "$file")

    case "$(media_type "$filename")" in
        image) source_images=$((source_images + 1)) ;;
        video) source_videos=$((source_videos + 1)) ;;
        *)
            # No soportado: no se copia, solo se cuenta para el resumen
            ext="(sin extensión)"
            [[ "$filename" == *.* ]] && ext=".${filename##*.}"
            ext="${ext,,}"
            unsupported_exts["$ext"]=$((${unsupported_exts["$ext"]:-0} + 1))
            unsupported_files=$((unsupported_files + 1))
            continue
            ;;
    esac

    echo -e "\n${YELLOW}📷 Procesando: $filename${NC}"
    
    # Obtener fecha de captura
    capture_info=$(get_capture_info "$file")

    if [ -n "$capture_info" ]; then
        IFS='|' read -r capture_date readable_date date_tag <<< "$capture_info"
        echo -e "   ${GREEN}📅 Created On: $readable_date ($date_tag)${NC}"

        # Crear directorio destino basado en la fecha
        date_dir="$DEST_DIR/$capture_date"
        mkdir -p "$date_dir"
        
        # Copiar archivo al directorio correspondiente
        if copy_unique "$file" "$date_dir"; then
            print_copy_result
            case "$COPY_STATUS" in
                identical) identical_files=$((identical_files + 1)) ;;
                renamed)   renamed_files=$((renamed_files + 1)) ;;
                *)         copied_files=$((copied_files + 1)) ;;
            esac
        else
            echo -e "   ${RED}❌ Error al copiar archivo${NC}"
            failed_files=$((failed_files + 1))
        fi
    else
        echo -e "   ${YELLOW}⚠️  No se pudo extraer fecha de captura${NC}"
        # Copiar a carpeta "unknown" para archivos sin fecha
        unknown_dir="$DEST_DIR/unknown"
        mkdir -p "$unknown_dir"
        if copy_unique "$file" "$unknown_dir"; then
            print_copy_result
            undated_files=$((undated_files + 1))
        else
            echo -e "   ${RED}❌ Error al copiar archivo${NC}"
            failed_files=$((failed_files + 1))
        fi
    fi
done < <(find "$SOURCE_DIR" -type f -print0)

# Contar lo que hay en el destino (incluye ejecuciones anteriores)
dest_images=0
dest_videos=0
while IFS= read -r -d '' file; do
    case "$(media_type "$file")" in
        image) dest_images=$((dest_images + 1)) ;;
        video) dest_videos=$((dest_videos + 1)) ;;
    esac
done < <(find "$DEST_DIR" -type f -print0)

# Detalle de extensiones no soportadas: "  (.aae: 10, .gif: 2)"
unsupported_detail=""
if [ "$unsupported_files" -gt 0 ]; then
    while IFS= read -r ext; do
        unsupported_detail+="${unsupported_detail:+, }$ext: ${unsupported_exts["$ext"]}"
    done < <(printf '%s\n' "${!unsupported_exts[@]}" | sort)
    unsupported_detail="  ($unsupported_detail)"
fi

echo -e "\n=================================================="
echo -e "${BLUE}📊 Resumen de procesamiento${NC}"
echo -e "${BLUE}📁 Origen: $SOURCE_DIR${NC}"
echo "   $((source_images + source_videos)) archivos ($source_images imágenes, $source_videos vídeos)"
echo -e "   ${GREEN}✅ Copiados:                $copied_files${NC}"
echo -e "   ${GREEN}✅ Renombrados con sufijo:  $renamed_files${NC}"
echo -e "   ${BLUE}⏭️  Idénticos omitidos:      $identical_files${NC}"
echo -e "   ${YELLOW}📁 Sin fecha ('unknown'):   $undated_files${NC}"
echo -e "   ${RED}❌ Errores de copia:        $failed_files${NC}"
echo -e "   ${YELLOW}⚠️  No soportados, sin copiar: $unsupported_files$unsupported_detail${NC}"
echo -e "${BLUE}📁 Destino: $DEST_DIR${NC}"
echo "   $((dest_images + dest_videos)) archivos ($dest_images imágenes, $dest_videos vídeos), incluidas ejecuciones anteriores"
echo -e "${GREEN}🎉 ¡Proceso completado!${NC}"
