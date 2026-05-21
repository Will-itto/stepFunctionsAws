#!/bin/bash

set -e

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${GREEN}🚀 Iniciando despliegue de Step Functions Demo${NC}"

# Validar requisitos
command -v terraform >/dev/null 2>&1 || { echo -e "${RED}❌ Terraform no está instalado${NC}" >&2; exit 1; }
command -v aws >/dev/null 2>&1 || { echo -e "${RED}❌ AWS CLI no está instalado${NC}" >&2; exit 1; }

# Validar autenticación AWS
echo -e "${YELLOW}🔐 Validando autenticación AWS...${NC}"
aws sts get-caller-identity || { echo -e "${RED}❌ No autenticado en AWS${NC}" >&2; exit 1; }

# Instalar dependencias Python
echo -e "${YELLOW}📦 Instalando dependencias Python...${NC}"
pip install boto3 --target ../lambdas/validar_pedido/ --upgrade
pip install boto3 --target ../lambdas/registrar_pedido/ --upgrade

# Inicializar Terraform
cd terraform
echo -e "${YELLOW}🔧 Inicializando Terraform...${NC}"
terraform init

# Validar configuración
echo -e "${YELLOW}✅ Validando configuración...${NC}"
terraform validate

# Planificar cambios
echo -e "${YELLOW}📋 Planificando despliegue...${NC}"
terraform plan -out=plan.out

# Aplicar cambios
echo -e "${GREEN}🚀 Aplicando infraestructura...${NC}"
terraform apply -auto-approve plan.out

# Obtener outputs
STATEMACHINE_ARN=$(terraform output -raw state_machine_arn)
DASHBOARD_URL=$(terraform output -raw cloudwatch_dashboard_url)

echo -e "${GREEN}✅ Despliegue completado exitosamente!${NC}"
echo -e "${GREEN}📍 State Machine ARN: ${STATEMACHINE_ARN}${NC}"
echo -e "${GREEN}📊 Dashboard CloudWatch: ${DASHBOARD_URL}${NC}"

# Ejecutar pruebas
echo -e "${YELLOW}🧪 Ejecutando pruebas...${NC}"

# Test 1: Pedido válido
echo -e "${GREEN}📝 Enviando pedido válido...${NC}"
aws stepfunctions start-execution \
    --state-machine-arn $STATEMACHINE_ARN \
    --name "test-valid-$(date +%s)" \
    --input '{"pedidoId": "PED-001", "monto": 150.00, "cliente": "Cliente Ejemplo"}'

# Test 2: Pedido inválido
echo -e "${RED}📝 Enviando pedido inválido...${NC}"
aws stepfunctions start-execution \
    --state-machine-arn $STATEMACHINE_ARN \
    --name "test-invalid-$(date +%s)" \
    --input '{"pedidoId": "PED-002", "monto": 0, "cliente": "Cliente Error"}'

echo -e "${GREEN}✅ Pruebas ejecutadas. Verifica en:${NC}"
echo -e "1. Consola Step Functions: https://console.aws.amazon.com/states/home?region=${AWS_REGION:-us-east-1}#/statemachines"
echo -e "2. CloudWatch Dashboard: ${DASHBOARD_URL}"
echo -e "3. DynamoDB Console: https://console.aws.amazon.com/dynamodb/home"