#!/bin/bash

# Backup script with verification and retry mechanism
# Copies specified source directories to a destination and verifies integrity

set -euo pipefail  # Exit on error, undefined vars, pipe failures

# Configuration
readonly SOURCE_DIRS=(
    "/home/isaac/Documents"
    "/home/isaac/Pictures/gallery"
)

readonly DESTINATION_BASE="/media/isaac/7493cdfd-c3b3-4bfb-aa03-6bb3af4e4069/isaac"
readonly SCRIPT_NAME=$(basename "$0")
readonly LOG_FILE="/tmp/${SCRIPT_NAME}.log"

# Colors for output
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly NC='\033[0m' # No Color

# Logging functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1" | tee -a "$LOG_FILE"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1" | tee -a "$LOG_FILE"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" | tee -a "$LOG_FILE"
}

# Check if destination directory exists and is writable
check_destination() {
    if [ ! -d "$DESTINATION_BASE" ]; then
        log_error "❌ Destination directory does not exist: $DESTINATION_BASE"
        log_error "💾 Please ensure the backup drive is mounted"
        exit 1
    fi
    
    if [ ! -w "$DESTINATION_BASE" ]; then
        log_error "🔒 Destination directory is not writable: $DESTINATION_BASE"
        exit 1
    fi
}

# Check if source directory exists
check_source() {
    local source_dir="$1"
    if [ ! -d "$source_dir" ]; then
        log_warn "⚠️  Source directory does not exist: $source_dir (skipping)"
        return 1
    fi
    return 0
}

# Verify files were copied correctly by comparing checksums
verify_backup() {
    local source_dir="$1"
    local dest_dir="$2"
    local failed_files=()
    
    log_info "🔍 Verifying backup for: $source_dir"
    
    # Find all files in source and check if they exist in destination
    while IFS= read -r -d '' file; do
        local rel_path="${file#$source_dir/}"
        local dest_file="$dest_dir/$rel_path"
        
        if [ ! -f "$dest_file" ]; then
            failed_files+=("$rel_path")
            log_error "📄❌ Missing file in backup: $rel_path"
            continue
        fi
        
        # Compare file sizes first (faster check)
        local source_size=$(stat -c%s "$file" 2>/dev/null || stat -f%z "$file" 2>/dev/null)
        local dest_size=$(stat -c%s "$dest_file" 2>/dev/null || stat -f%z "$dest_file" 2>/dev/null)
        
        if [ "$source_size" != "$dest_size" ]; then
            failed_files+=("$rel_path")
            log_error "📏❌ Size mismatch for: $rel_path (source: $source_size, dest: $dest_size)"
            continue
        fi
        
        # Compare checksums for integrity verification
        local source_checksum=$(md5sum "$file" 2>/dev/null | cut -d' ' -f1 || sha256sum "$file" 2>/dev/null | cut -d' ' -f1)
        local dest_checksum=$(md5sum "$dest_file" 2>/dev/null | cut -d' ' -f1 || sha256sum "$dest_file" 2>/dev/null | cut -d' ' -f1)
        
        if [ "$source_checksum" != "$dest_checksum" ]; then
            failed_files+=("$rel_path")
            log_error "🔐❌ Checksum mismatch for: $rel_path"
        fi
    done < <(find "$source_dir" -type f -print0 2>/dev/null)
    
    if [ ${#failed_files[@]} -eq 0 ]; then
        log_info "✅ Verification successful for: $source_dir"
        return 0
    else
        log_error "❌ Verification failed for $source_dir: ${#failed_files[@]} file(s) failed"
        return 1
    fi
}

# Perform backup using rsync
perform_backup() {
    local source_dir="$1"
    local dest_dir="$2"
    
    log_info "📦 Starting backup: $source_dir -> $dest_dir"
    
    # Create destination directory if it doesn't exist
    mkdir -p "$dest_dir"
    
    # Use rsync with checksum verification and progress
    if rsync -avh --checksum --progress "$source_dir/" "$dest_dir/" 2>&1 | tee -a "$LOG_FILE"; then
        log_info "✅ Backup completed: $source_dir"
        return 0
    else
        log_error "❌ Backup failed: $source_dir"
        return 1
    fi
}

# Main backup function with retry logic
backup_directory() {
    local source_dir="$1"
    local dest_dir="$2"
    local attempt=1
    local max_attempts=2
    
    while [ $attempt -le $max_attempts ]; do
        log_info "🔄 Backup attempt $attempt of $max_attempts for: $source_dir"
        
        # Perform backup
        if perform_backup "$source_dir" "$dest_dir"; then
            # Verify backup
            if verify_backup "$source_dir" "$dest_dir"; then
                log_info "🎉 Backup and verification successful for: $source_dir"
                return 0
            else
                log_warn "⚠️  Verification failed, will retry..."
            fi
        else
            log_warn "⚠️  Backup failed, will retry..."
        fi
        
        attempt=$((attempt + 1))
        
        if [ $attempt -le $max_attempts ]; then
            log_info "⏳ Waiting 2 seconds before retry..."
            sleep 2
        fi
    done
    
    log_error "❌ Backup failed after $max_attempts attempts for: $source_dir"
    return 1
}

# Main execution
main() {
    log_info "🚀 Starting backup process..."
    log_info "📝 Log file: $LOG_FILE"
    
    # Check destination
    check_destination
    
    local failed_backups=()
    local success_count=0
    
    # Process each source directory
    for source_dir in "${SOURCE_DIRS[@]}"; do
        if ! check_source "$source_dir"; then
            continue
        fi
        
        # Extract directory name from path for destination
        local dir_name=$(basename "$source_dir")
        local dest_dir="$DESTINATION_BASE/$dir_name"
        
        if backup_directory "$source_dir" "$dest_dir"; then
            success_count=$((success_count + 1))
        else
            failed_backups+=("$source_dir")
        fi
    done
    
    # Summary
    echo ""
    log_info "📊 === Backup Summary ==="
    log_info "✅ Successful backups: $success_count/${#SOURCE_DIRS[@]}"
    
    if [ ${#failed_backups[@]} -gt 0 ]; then
        log_error "❌ Failed backups:"
        for failed in "${failed_backups[@]}"; do
            log_error "  ❌ $failed"
        done
        exit 1
    else
        log_info "🎉 All backups completed successfully! ✅"
        exit 0
    fi
}

# Run main function
main "$@"
