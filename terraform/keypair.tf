# The SSH key pair for the three servers, created by Terraform. deploy.sh and the checker expect:
#   - the key pair is named votingapp-<your handle> (the whole class shares one AWS account)
#   - the private key is written to votingapp.pem in the root of the repository (never commit it)
#   - all three servers use this one key pair

# Generates a new SSH key pair (private + public key) locally.
# ED25519 is a modern algorithm: short keys, strong security.
resource "tls_private_key" "ssh" {
  algorithm = "ED25519"
}

# Uploads the public key to AWS with the name votingapp-<handle>.
# local.student is the handle defined in providers.tf.
resource "aws_key_pair" "main" {
  key_name   = "votingapp-${local.student}"
  public_key = tls_private_key.ssh.public_key_openssh
}

# Saves the private key as votingapp.pem in the root of the repository.
# Permissions 0600 (owner read/write only) are required by SSH.
# The .gitignore already excludes *.pem, so it is never committed.
resource "local_sensitive_file" "private_key" {
  content         = tls_private_key.ssh.private_key_openssh
  filename        = "${path.module}/../votingapp.pem"
  file_permission = "0600"
}
