#!/bin/bash

set -e

echo -e "${RED}🗑️ Destruyendo infraestructura...${NC}"

cd terraform
terraform destroy -auto-approve

echo -e "${GREEN}✅ Recursos eliminados${NC}"