import json
import boto3
import os
from datetime import datetime
import logging
from decimal import Decimal

logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Clientes AWS
dynamodb = boto3.resource('dynamodb')
sns = boto3.client('sns')
cloudwatch = boto3.client('cloudwatch')

table_name = os.environ.get('PEDIDOS_TABLE', 'PedidosDemo')
topic_arn = os.environ.get('SNS_TOPIC_ARN', '')
table = dynamodb.Table(table_name)

class DecimalEncoder(json.JSONEncoder):
    """Para serializar Decimal de DynamoDB"""
    def default(self, obj):
        if isinstance(obj, Decimal):
            return float(obj)
        return super(DecimalEncoder, self).default(obj)

def lambda_handler(event, context):
    """
    Registra el pedido definitivamente y envía notificaciones
    """
    logger.info(f"Registrando pedido: {json.dumps(event, cls=DecimalEncoder)}")
    
    pedido_id = event.get('pedidoId')
    monto = event.get('monto')
    cliente = event.get('cliente')
    
    try:
        # Actualizar estado en DynamoDB
        response = table.update_item(
            Key={'pedidoId': pedido_id},
            UpdateExpression="SET #estado = :estado, fecha_registro = :fecha, #monto = :monto, cliente = :cliente",
            ExpressionAttributeNames={
                '#estado': 'estado',
                '#monto': 'monto'
            },
            ExpressionAttributeValues={
                ':estado': 'REGISTRADO',
                ':fecha': datetime.utcnow().isoformat(),
                ':monto': Decimal(str(monto)),
                ':cliente': cliente
            },
            ReturnValues="ALL_NEW"
        )
        
        logger.info(f"Pedido {pedido_id} actualizado en DynamoDB")
        
        # Enviar notificación exitosa por SNS
        mensaje = {
            'pedidoId': pedido_id,
            'cliente': cliente,
            'monto': monto,
            'estado': 'REGISTRADO',
            'fecha': datetime.utcnow().isoformat(),
            'mensaje': f"Pedido {pedido_id} registrado exitosamente"
        }
        
        if topic_arn:
            sns.publish(
                TopicArn=topic_arn,
                Message=json.dumps(mensaje),
                Subject=f"Pedido Registrado - {pedido_id}"
            )
        
        # Métricas CloudWatch
        enviar_metrica('PedidosRegistrados', 1)
        enviar_metrica('MontoPromedio', monto, 'None')
        
        # Métrica personalizada para dashboard
        enviar_metrica_con_dimensiones('PedidosPorCliente', 1, [{'Name': 'Cliente', 'Value': cliente}])
        
        return {
            'statusCode': 200,
            'pedidoId': pedido_id,
            'mensaje': 'Pedido registrado exitosamente',
            'data': response.get('Attributes', {})
        }
        
    except Exception as e:
        logger.error(f"Error registrando pedido: {str(e)}")
        enviar_metrica('ErroresRegistro', 1)
        
        # Enviar notificación de error
        if topic_arn:
            sns.publish(
                TopicArn=topic_arn,
                Message=f"Error registrando pedido {pedido_id}: {str(e)}",
                Subject="ERROR - Registro de Pedido"
            )
        
        raise e

def enviar_metrica(metric_name, value, unit='Count'):
    """Envía métricas simples a CloudWatch"""
    try:
        cloudwatch.put_metric_data(
            Namespace='StepFunctionsDemo',
            MetricData=[
                {
                    'MetricName': metric_name,
                    'Value': value,
                    'Unit': unit,
                    'Dimensions': [{'Name': 'Environment', 'Value': 'Production'}]
                }
            ]
        )
    except Exception as e:
        logger.error(f"Error en métrica: {str(e)}")

def enviar_metrica_con_dimensiones(metric_name, value, dimensions):
    """Envía métricas con dimensiones personalizadas"""
    try:
        cloudwatch.put_metric_data(
            Namespace='StepFunctionsDemo',
            MetricData=[
                {
                    'MetricName': metric_name,
                    'Value': value,
                    'Unit': 'Count',
                    'Dimensions': dimensions
                }
            ]
        )
    except Exception as e:
        logger.error(f"Error en métrica con dimensiones: {str(e)}")