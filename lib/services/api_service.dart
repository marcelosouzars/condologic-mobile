// ==========================================>>> api_service.dart (MOBILE)
import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'http_auth.dart' as http; // envia o token de login junto
import '../database_helper.dart';

class ApiService {
  final String baseUrl = "https://condologic-backend.onrender.com";
  final DatabaseHelper dbHelper = DatabaseHelper();

  // TRAVA DE SEGURANÇA: Impede que o botão manual e o auto-sync briguem pela mesma foto
  static bool _isSyncing = false; 

  Future<List<dynamic>> getCondominiosUsuario(int usuarioId, String nivel) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/admin/condominios?usuario_id=$usuarioId&nivel=$nivel')
      ).timeout(const Duration(seconds: 20)); // Aumentado
      
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  Future<List<dynamic>> getUnidadesLocais() async {
    return await dbHelper.getUnidadesCache();
  }

  Future<bool> baixarCargaDoServidor(int tenantId) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/dashboard/unidades?tenant_id=$tenantId')
      ).timeout(const Duration(seconds: 30)); // Aumentado para suportar Cold Start
      
      if (response.statusCode == 200) {
        final List<dynamic> unidades = jsonDecode(response.body);
        await dbHelper.salvarUnidadesCache(unidades);
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  Future<int> sincronizarPendenciasOffline(int tenantId) async {
    if (_isSyncing) return 0; // Se já estiver sincronizando, aborta a nova tentativa silenciosamente
    
    final pendencias = await dbHelper.buscarPendentes();
    if (pendencias.isEmpty) return 0; 

    _isSyncing = true; // TRANCANDO A PORTA
    int enviosComSucesso = 0;

    for (var p in pendencias) {
      try {
        File foto = File(p['caminho_foto']);
        if (!await foto.exists()) {
          await dbHelper.marcarComoEnviado(p['id']); 
          continue;
        }

        final bytes = await foto.readAsBytes();
        String base64Image = base64Encode(bytes);

        // TIMEOUT AUMENTADO PARA 30s: Dá tempo do Render acordar e do 4G enviar a foto
        final response = await http.post(
          Uri.parse('$baseUrl/api/leitura/salvar'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'image': base64Image,
            'medidor_id': p['medidor_id'],
            'tenant_id': tenantId,
            'leitura_anterior': p['leitura_anterior'] ?? "0",
            'valor_lido': p['valor_lido'],
            'origem_dado': p['origem_dado'] ?? 'MANUAL_OFFLINE',
            'valor_ia': p['valor_ia'] ?? 0.0,
            'troca_relogio': p['troca_relogio'] == 1
          }),
        ).timeout(const Duration(seconds: 30)); 

        if (response.statusCode == 200) {
          await dbHelper.marcarComoEnviado(p['id']);
          enviosComSucesso++;
        }
      } catch (e) {
        print("Aguardando melhor sinal ou servidor acordar para o ID ${p['id']}");
      }
    }
    
    _isSyncing = false; // DESTRANCANDO A PORTA
    return enviosComSucesso;
  }
}