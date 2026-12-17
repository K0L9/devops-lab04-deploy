# Reverse proxy dla blue-green: konfiguracja wbudowana w obraz,
# a wybór aktywnego koloru trzymany w wolumenie /etc/nginx/active.
FROM nginx:1.27-alpine
COPY default.conf /etc/nginx/conf.d/default.conf
COPY active.conf /etc/nginx/active-default.conf
# przy pierwszym starcie wolumen jest pusty -> kopiujemy domyślny wybór (blue)
COPY 10-active-color.sh /docker-entrypoint.d/10-active-color.sh
RUN chmod +x /docker-entrypoint.d/10-active-color.sh
