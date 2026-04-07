#!/bin/bash

# Script para corregir repositorios duplicados de APT y configurar Microsoft Edge correctamente
# Ejecutar con: sudo ./fix_apt_duplicates.sh

if [ "$EUID" -ne 0 ]; then
  echo "❌ Error: This script must be run as root (using sudo)"
  echo "Please run: sudo $0"
  exit 1
fi

echo "🔍 Checking for duplicate repositories..."

# Repositorio oficial de Microsoft Edge
EDGE_REPO_OFFICIAL="deb [arch=amd64] https://packages.microsoft.com/repos/edge stable main"

# Verificar si ambos archivos existen y tienen el mismo repositorio
if [ -f "/etc/apt/sources.list.d/google-chrome.list" ] && [ -f "/etc/apt/sources.list.d/microsoft-edge.list" ]; then
  CHROME_REPO=$(grep "^deb" /etc/apt/sources.list.d/google-chrome.list | head -1)
  EDGE_REPO=$(grep "^deb" /etc/apt/sources.list.d/microsoft-edge.list | head -1)
  
  if [ "$CHROME_REPO" = "$EDGE_REPO" ] && [ -n "$CHROME_REPO" ]; then
    echo "⚠️  Found duplicate repository configuration!"
    echo "   Chrome: $CHROME_REPO"
    echo "   Edge:   $EDGE_REPO"
    echo ""
    echo "📝 Configuring Microsoft Edge with its official repository..."
    
    # Verificar si la clave GPG de Microsoft está presente
    if [ ! -f "/etc/apt/trusted.gpg.d/microsoft-edge.gpg" ] && [ ! -f "/etc/apt/trusted.gpg.d/microsoft.gpg" ]; then
      echo "🔑 Adding Microsoft GPG key..."
      curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor > /tmp/microsoft.gpg
      install -o root -g root -m 644 /tmp/microsoft.gpg /etc/apt/trusted.gpg.d/microsoft-edge.gpg
      rm /tmp/microsoft.gpg
      echo "✅ Microsoft GPG key added."
    else
      echo "✅ Microsoft GPG key already present."
    fi
    
    # Reemplazar la línea incorrecta con el repositorio oficial de Microsoft Edge
    sed -i "s|^deb \[arch=amd64\] https://dl.google.com/linux/chrome/deb/ stable main|$EDGE_REPO_OFFICIAL|" /etc/apt/sources.list.d/microsoft-edge.list
    
    echo "✅ Fixed! Microsoft Edge now uses its official repository."
    echo ""
    echo "📋 Updated microsoft-edge.list:"
    cat /etc/apt/sources.list.d/microsoft-edge.list
  else
    echo "✅ No duplicate repositories found."
    echo "   Chrome: $CHROME_REPO"
    echo "   Edge:   $EDGE_REPO"
    
    # Verificar si Edge está usando el repositorio correcto
    if [ "$EDGE_REPO" != "$EDGE_REPO_OFFICIAL" ]; then
      echo ""
      echo "⚠️  Microsoft Edge is not using the official repository."
      echo "   Current: $EDGE_REPO"
      echo "   Should be: $EDGE_REPO_OFFICIAL"
      echo ""
      read -p "Do you want to update it? (y/n) " -n 1 -r
      echo
      if [[ $REPLY =~ ^[Yy]$ ]]; then
        # Verificar si la clave GPG de Microsoft está presente
        if [ ! -f "/etc/apt/trusted.gpg.d/microsoft-edge.gpg" ] && [ ! -f "/etc/apt/trusted.gpg.d/microsoft.gpg" ]; then
          echo "🔑 Adding Microsoft GPG key..."
          curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor > /tmp/microsoft.gpg
          install -o root -g root -m 644 /tmp/microsoft.gpg /etc/apt/trusted.gpg.d/microsoft-edge.gpg
          rm /tmp/microsoft.gpg
        fi
        
        # Reemplazar la línea con el repositorio oficial
        sed -i "s|^deb.*|$EDGE_REPO_OFFICIAL|" /etc/apt/sources.list.d/microsoft-edge.list
        echo "✅ Updated to official Microsoft Edge repository."
      fi
    fi
  fi
else
  echo "⚠️  One or both repository files are missing."
fi

echo ""
echo "🧪 Testing APT configuration..."
apt-get update 2>&1 | grep -E "(W:|E:)" || echo "✅ No warnings or errors found!"
