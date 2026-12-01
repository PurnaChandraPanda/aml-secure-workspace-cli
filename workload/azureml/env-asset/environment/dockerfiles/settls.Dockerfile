FROM mcr.microsoft.com/azureml/openmpi4.1.0-ubuntu22.04:latest

# Enforce the TLSv1.2 for global outbound calls from this docker instance
RUN cat > /opt/miniconda/ssl/openssl-tls12.cnf <<'EOF'
openssl_conf = openssl_init

[openssl_init]
ssl_conf = ssl_sect

[ssl_sect]
system_default = system_default_sect

[system_default_sect]
MinProtocol = TLSv1.2
MaxProtocol = TLSv1.2
EOF

ENV OPENSSL_CONF=/opt/miniconda/ssl/openssl-tls12.cnf

RUN pip install azureml-defaults==1.62.0
