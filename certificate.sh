#!/bin/zsh
# Create a certificate for signing the app, and add it to the login keychain.
# This is free, and only has to be done once.
#
# macOS then recognizes different builds as the same app, and does not ask for
# permission to use Bluetooth again. It does not make the app trusted on other
# computers.

set -euo pipefail

name=hpctl-macos-gui

if security find-certificate -c $name >/dev/null 2>&1; then
    echo "There already is a certificate named $name in your keychain."
    exit
fi

# The private key is only stored in the keychain.
folder=$(mktemp -d)
trap 'rm -rf $folder' EXIT
password=$(/usr/bin/openssl rand -hex 16)

cat > $folder/config <<END
[req]
distinguished_name = name
x509_extensions = extensions
prompt = no
[name]
CN = $name
[extensions]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
END

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config $folder/config \
    -keyout $folder/key.pem -out $folder/certificate.pem 2>/dev/null
/usr/bin/openssl pkcs12 -export -name $name -inkey $folder/key.pem -in $folder/certificate.pem \
    -out $folder/identity.p12 -passout pass:$password
security import $folder/identity.p12 -P $password -T /usr/bin/codesign >/dev/null

echo "Created the certificate $name."
echo "macOS asks for your password when it is used for the first time. Choose \"Always Allow\"."
