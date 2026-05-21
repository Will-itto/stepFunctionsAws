output "state_machine_arn" {
  description = "ARN de la State Machine"
  value       = aws_sfn_state_machine.pedidos.arn
}

output "dynamodb_table_name" {
  description = "Nombre de la tabla DynamoDB"
  value       = aws_dynamodb_table.pedidos.name
}

output "sns_topic_arn" {
  description = "ARN del tópico SNS"
  value       = aws_sns_topic.pedidos.arn
}

output "cloudwatch_dashboard_url" {
  description = "URL del Dashboard de CloudWatch"
  value       = "https://console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${aws_cloudwatch_dashboard.stepfunctions.dashboard_name}"
}

output "test_commands" {
  description = "Comandos para probar"
  value = {
    valid_pedido = "aws stepfunctions start-execution --state-machine-arn ${aws_sfn_state_machine.pedidos.arn} --name test-$(date +%s) --input '{\"pedidoId\": \"PED-001\", \"monto\": 150.00, \"cliente\": \"Cliente A\"}'"
    invalid_pedido = "aws stepfunctions start-execution --state-machine-arn ${aws_sfn_state_machine.pedidos.arn} --name test-$(date +%s) --input '{\"pedidoId\": \"PED-002\", \"monto\": 0, \"cliente\": \"Cliente B\"}'"
  }
}