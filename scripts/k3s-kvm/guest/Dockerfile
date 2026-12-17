# For existing dockur/windows derivatives with a custom disk initialization script.
ARG BASE_IMAGE=sibei/nemesiis:latest-kvm
FROM ${BASE_IMAGE}
ARG ORIGINAL_ENTRYPOINT=/usr/local/bin/nemesiis-entrypoint.sh
RUN test -x "$ORIGINAL_ENTRYPOINT" && test -x /usr/bin/tini && \
    ln -s "$ORIGINAL_ENTRYPOINT" /usr/local/bin/gzctf-original-entry
COPY --chmod=0755 guest-resources.sh /usr/local/bin/guest-resources.sh
ENTRYPOINT ["/usr/bin/tini", "-s", "/usr/local/bin/guest-resources.sh", "/usr/local/bin/gzctf-original-entry"]
