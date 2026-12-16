# Image de base : WordPress officiel
FROM wordpress

# Configuration PHP personnalisée (taille d'upload des médias)
COPY uploads.ini /usr/local/etc/php/conf.d/uploads.ini

# Port HTTP utilisé par Apache
EXPOSE 80

# Vérifie toutes les 30 s que WordPress répond
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -fs -o /dev/null http://localhost/wp-login.php || exit 1

  