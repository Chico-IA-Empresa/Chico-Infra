# Valores reais ficam em arquivo privado fora do Git (ver Chico-Prod-privado).
account_id        = "306915830875"
owner             = "Felipe"
cost_center       = "Chico-IA"
provision_enabled = true
subnet_ids        = ["subnet-02a5ca81eb097f4e6", "subnet-044efb2deacea21a1"] # data subnets de prod
cache_sg_id       = "sg-0bba05aa0661aa8b8"
availability_zone = "sa-east-1b" # mesma AZ do RDS database-1
valkey_version    = "8.2"
cache_app_users = {
  chico-api = { access_string = "on ~* &* +@all -@admin", url_secret = "arn:aws:secretsmanager:sa-east-1:306915830875:secret:/chico/prod/api/REDIS_URL-cBtTLA" }
}
alarm_topic_arns = ["arn:aws:sns:sa-east-1:306915830875:chico-prod-operations"]
# credit_approval: copiar o bloco de envs/prod (mesma conta, mesma evidência).
