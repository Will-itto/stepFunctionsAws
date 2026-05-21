import json
import boto3
import os
from datetime import datetime
import logging

# Configurar logging para CloudWatch
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Cliente de DynamoDB
dynamodb = boto3.resource('dynamodb')
table_name = os.environ.get('PEDIDOS_TABLE', 'PedidosDemo')
table = dynamodb.Table(table_name)

def lambda_handler(event, context):
    """
    Valida un pedido y registra métricas en CloudWatch
    """
    logger.info(f"Evento recibido: {json.dumps(event)}")
    
    # Extraer datos del pedido
    pedido = event
    pedido_id = pedido.get('pedidoId')
    monto = pedido.get('monto', 0)
    cliente = pedido.get('cliente', 'Desconocido')
    
    # Validaciones
    errores = []
    
    if not pedido_id:
        errores.append("Falta pedidoId")
    
    if monto <= 0:
        errores.append("Monto debe ser mayor a 0")
    
    if monto > 10000:
        errores.append("Monto excede el límite de $10,000")
    
    if len(errores) > 0:
        # Registrar métrica de pedido rechazado
        enviar_metrica_cloudwatch('PedidosRechazados', 1)
        
        return {
            'valido': False,
            'pedidoId': pedido_id,
            'errores': errores,
            'timestamp': datetime.utcnow().isoformat()
        }
    
    # Guardar pedido validado temporalmente en DynamoDB
    try:
        item = {
            'pedidoId': pedido_id,
            'estado': 'VALIDADO',
            'monto': monto,
            'cliente': cliente,
            'fecha_validacion': datetime.utcnow().isoformat(),
            'ttl': int(datetime.utcnow().timestamp()) + 3600  # Expira en 1 hora
        }
        
        table.put_item(Item=item)
        logger.info(f"Pedido {pedido_id} guardado en DynamoDB")
        
        # Registrar métrica de pedido validado
        enviar_metrica_cloudwatch('PedidosValidados', 1)
        enviar_metrica_cloudwatch('MontoTotalPedidos', monto)
        
        return {
            'valido': True,
            'pedidoId': pedido_id,
            'monto': monto,
            'cliente': cliente,
            'mensaje': 'Pedido válido',
            'timestamp': datetime.utcnow().isoformat()
        }
        
    except Exception as e:
        logger.error(f"Error guardando en DynamoDB: {str(e)}")
        enviar_metrica_cloudwatch('ErroresDynamoDB', 1)
        raise e

def enviar_metrica_cloudwatch(metric_name, value, unit='Count'):
    """
    Envía métricas personalizadas a CloudWatch
    """
    cloudwatch = boto3.client('cloudwatch')
    
    try:
        cloudwatch.put_metric_data(
            Namespace='StepFunctionsDemo',
            MetricData=[
                {
                    'MetricName': metric_name,
                    'Value': value,
                    'Unit': unit,
                    'Dimensions': [
                        {
                            'Name': 'Environment',
                            'Value': 'Production'
                        }
                    ]
                }
            ]
        )
        logger.info(f"Métrica {metric_name} enviada: {value}")
    except Exception as e:
        logger.error(f"Error enviando métrica: {str(e)}")