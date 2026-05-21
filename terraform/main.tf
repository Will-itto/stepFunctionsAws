terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Recurso aleatorio para nombres únicos
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

# DynamoDB Table
resource "aws_dynamodb_table" "pedidos" {
  name         = "PedidosDemo-${random_string.suffix.result}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "pedidoId"

  attribute {
    name = "pedidoId"
    type = "S"
  }

  # GSI para consultas por estado
  global_secondary_index {
    name            = "EstadoIndex"
    hash_key        = "estado"
    projection_type = "ALL"
  }

  # GSI para consultas por cliente
  global_secondary_index {
    name            = "ClienteIndex"
    hash_key        = "cliente"
    projection_type = "ALL"
  }

  ttl {
    attribute_name = "ttl"
    enabled        = true
  }

  tags = {
    Name        = "PedidosDemo"
    Environment = var.environment
  }
}

# SNS Topic
resource "aws_sns_topic" "pedidos" {
  name = "pedidos-notifications-${random_string.suffix.result}"
  
  tags = {
    Environment = var.environment
  }
}

# Suscripción email (opcional)
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.pedidos.arn
  protocol  = "email"
  endpoint  = var.notification_email
}

# CloudWatch Log Groups para Lambdas
resource "aws_cloudwatch_log_group" "validar_pedido" {
  name              = "/aws/lambda/validar-pedido-${random_string.suffix.result}"
  retention_in_days = var.log_retention_days
  
  tags = {
    Environment = var.environment
  }
}

resource "aws_cloudwatch_log_group" "registrar_pedido" {
  name              = "/aws/lambda/registrar-pedido-${random_string.suffix.result}"
  retention_in_days = var.log_retention_days
  
  tags = {
    Environment = var.environment
  }
}

# CloudWatch Dashboard
resource "aws_cloudwatch_dashboard" "stepfunctions" {
  dashboard_name = "StepFunctionsDemo-${random_string.suffix.result}"
  
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric",
        properties = {
          metrics = [
            ["AWS/States", "ExecutionsSucceeded", "StateMachineArn", aws_sfn_state_machine.pedidos.arn],
            ["AWS/States", "ExecutionsFailed", "StateMachineArn", aws_sfn_state_machine.pedidos.arn]
          ],
          period = 300,
          stat = "Sum",
          region = var.aws_region,
          title = "Ejecuciones de Step Functions"
        }
      },
      {
        type = "metric",
        properties = {
          metrics = [
            ["StepFunctionsDemo", "PedidosValidados", { stat = "Sum" }],
            ["StepFunctionsDemo", "PedidosRechazados", { stat = "Sum" }],
            ["StepFunctionsDemo", "PedidosRegistrados", { stat = "Sum" }]
          ],
          period = 300,
          stat = "Sum",
          region = var.aws_region,
          title = "Métricas de Pedidos"
        }
      },
      {
        type = "metric",
        properties = {
          metrics = [
            ["StepFunctionsDemo", "MontoTotalPedidos", { stat = "Sum" }],
            ["StepFunctionsDemo", "MontoPromedio", { stat = "Average" }]
          ],
          period = 300,
          region = var.aws_region,
          title = "Métricas Monetarias"
        }
      },
      {
        type = "log",
        properties = {
          query = "SOURCE '/aws/lambda/validar-pedido-${random_string.suffix.result}' | fields @timestamp, @message | sort @timestamp desc | limit 20",
          region = var.aws_region,
          title = "Logs Recientes - Validar Pedido"
        }
      },
      {
        type = "log",
        properties = {
          query = "SOURCE '/aws/lambda/registrar-pedido-${random_string.suffix.result}' | fields @timestamp, @message | sort @timestamp desc | limit 20",
          region = var.aws_region,
          title = "Logs Recientes - Registrar Pedido"
        }
      }
    ]
  })
}

# Alarma CloudWatch para errores
resource "aws_cloudwatch_metric_alarm" "pedidos_errores" {
  alarm_name          = "stepfunctions-demo-errores-${random_string.suffix.result}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name        = "ExecutionsFailed"
  namespace          = "AWS/States"
  period             = 300
  statistic          = "Sum"
  threshold          = 1
  alarm_description  = "Alerta cuando hay fallos en las ejecuciones"
  
  dimensions = {
    StateMachineArn = aws_sfn_state_machine.pedidos.arn
  }
  
  alarm_actions = [aws_sns_topic.pedidos.arn]
}

# Lambda Functions (empaquetadas con Python)
data "archive_file" "validar_pedido" {
  type        = "zip"
  source_dir  = "../lambdas/validar_pedido"
  output_path = "/tmp/validar_pedido.zip"
}

data "archive_file" "registrar_pedido" {
  type        = "zip"
  source_dir  = "../lambdas/registrar_pedido"
  output_path = "/tmp/registrar_pedido.zip"
}

resource "aws_lambda_function" "validar_pedido" {
  filename         = "/tmp/validar_pedido.zip"
  function_name    = "validar-pedido-${random_string.suffix.result}"
  role            = aws_iam_role.lambda_role.arn
  handler         = "lambda_function.lambda_handler"
  runtime         = "python3.11"
  timeout         = 30
  memory_size     = 256
  
  environment {
    variables = {
      PEDIDOS_TABLE = aws_dynamodb_table.pedidos.name
      LOG_LEVEL     = "INFO"
    }
  }
  
  tags = {
    Environment = var.environment
  }
  
  depends_on = [aws_cloudwatch_log_group.validar_pedido]
}

resource "aws_lambda_function" "registrar_pedido" {
  filename         = "/tmp/registrar_pedido.zip"
  function_name    = "registrar-pedido-${random_string.suffix.result}"
  role            = aws_iam_role.lambda_role.arn
  handler         = "lambda_function.lambda_handler"
  runtime         = "python3.11"
  timeout         = 30
  memory_size     = 256
  
  environment {
    variables = {
      PEDIDOS_TABLE = aws_dynamodb_table.pedidos.name
      SNS_TOPIC_ARN = aws_sns_topic.pedidos.arn
      LOG_LEVEL     = "INFO"
    }
  }
  
  tags = {
    Environment = var.environment
  }
  
  depends_on = [aws_cloudwatch_log_group.registrar_pedido]
}

# Step Functions State Machine
resource "aws_sfn_state_machine" "pedidos" {
  name     = "ProcesamientoPedidos-${random_string.suffix.result}"
  role_arn = aws_iam_role.stepfunctions_role.arn
  
  definition = jsonencode({
    Comment = "Procesamiento de pedidos con DynamoDB y CloudWatch",
    StartAt = "ValidarPedido",
    States = {
      ValidarPedido = {
        Type = "Task",
        Resource = aws_lambda_function.validar_pedido.arn,
        Next = "EsValido",
        Catch = [
          {
            ErrorEquals = ["States.ALL"],
            Next = "NotificarError",
            ResultPath = "$.error"
          }
        ]
      },
      EsValido = {
        Type = "Choice",
        Choices = [
          {
            Variable = "$.valido",
            BooleanEquals = true,
            Next = "RegistrarPedido"
          }
        ],
        Default = "NotificarError"
      },
      RegistrarPedido = {
        Type = "Task",
        Resource = aws_lambda_function.registrar_pedido.arn,
        Retry = [
          {
            ErrorEquals = ["Lambda.ServiceException", "Lambda.AWSLambdaException"],
            IntervalSeconds = 2,
            MaxAttempts = 3,
            BackoffRate = 2.0
          }
        ],
        Catch = [
          {
            ErrorEquals = ["States.ALL"],
            Next = "NotificarError",
            ResultPath = "$.error"
          }
        ],
        End = true
      },
      NotificarError = {
        Type = "Task",
        Resource = "arn:aws:states:::sns:publish",
        Parameters = {
          TopicArn = aws_sns_topic.pedidos.arn,
          Message = {
            "Input.$" = "$"
          },
          Subject = "ERROR - Pedido Inválido"
        },
        End = true
      }
    }
  })
}

# Outputs
output "state_machine_arn" {
  value = aws_sfn_state_machine.pedidos.arn
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.pedidos.name
}

output "sns_topic_arn" {
  value = aws_sns_topic.pedidos.arn
}

output "cloudwatch_dashboard_name" {
  value = aws_cloudwatch_dashboard.stepfunctions.dashboard_name
}