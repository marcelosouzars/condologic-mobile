// ==========================================>>> dashboard_screen.dart (MOBILE)
import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:async';
import '../services/http_auth.dart' as http; // envia o token de login junto
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'login_screen.dart';
import 'leitura_screen.dart';
import '../services/api_service.dart';

class DashboardScreen extends StatefulWidget {
  final Map user;
  const DashboardScreen({super.key, required this.user});

  @override
  _DashboardScreenState createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  List<dynamic> _todasUnidades = [];
  List<String> _blocos = [];

  bool _condominioSelecionado = false;
  String? _blocoSelecionado;
  String? _andarSelecionado;
  String? _unidadeSelecionada;
  
  bool isLoading = true;
  Timer? _syncTimer;
  late StreamSubscription<List<ConnectivityResult>> _subscription;
  
  String _nomeCondominioCachado = "";

  @override
  void initState() {
    super.initState();
    _buscarNomeCondominioPorTenant();
    _carregarDados().then((_) {
      _verificarCargaInicialAutomatica();
    });

    _syncTimer = Timer.periodic(const Duration(seconds: 60), (_) => _sincronizarAutomaticamente());
    _subscription = Connectivity().onConnectivityChanged.listen((List<ConnectivityResult> results) {
      if (results.isNotEmpty && !results.contains(ConnectivityResult.none)) {
        _sincronizarAutomaticamente();
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _subscription.cancel();
    super.dispose();
  }

  Future<void> _buscarNomeCondominioPorTenant() async {
    int tenantId = widget.user['tenant_id'] ?? 1;
    SharedPreferences prefs = await SharedPreferences.getInstance();
    
    String? cache = prefs.getString('tenant_nome_$tenantId');
    if (cache != null && cache.isNotEmpty) {
      if (mounted) setState(() => _nomeCondominioCachado = cache);
    }

    try {
      var conectividade = await Connectivity().checkConnectivity();
      if (!conectividade.contains(ConnectivityResult.none)) {
        final baseUrl = "https://condologic-backend.onrender.com";
        final response = await http.get(Uri.parse('$baseUrl/api/admin/tenant/$tenantId')).timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) {
          var data = jsonDecode(response.body);
          String nomeReal = data['nome'] ?? ''; 
          if (nomeReal.isNotEmpty) {
            prefs.setString('tenant_nome_$tenantId', nomeReal);
            if (mounted) setState(() => _nomeCondominioCachado = nomeReal);
          }
        }
      }
    } catch (e) {}
  }

  Future<void> _verificarCargaInicialAutomatica() async {
    if (_todasUnidades.isEmpty) {
      List<ConnectivityResult> conectividade = await Connectivity().checkConnectivity();
      if (conectividade.isNotEmpty && !conectividade.contains(ConnectivityResult.none)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Sincronizando dados do condomínio..."), backgroundColor: Colors.blue)
          );
        }
        await _baixarCargaDoPredio();
      }
    }
  }

  Future<void> _fazerLogout() async {
    final listaPendentes = await ApiService().dbHelper.buscarPendentes();
    int pendentes = listaPendentes.length;

    if (pendentes > 0) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(children: [Icon(Icons.warning, color: Colors.red), SizedBox(width: 10), Text("Atenção!")]),
          content: Text("Você tem $pendentes foto(s) na fila aguardando internet.\n\nSe sair agora, os dados continuarão salvos de forma segura no telefone, mas só serão enviados para a nuvem no seu próximo login. Deseja sair?"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx), 
              child: const Text("CANCELAR", style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold))
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                SharedPreferences prefs = await SharedPreferences.getInstance();
                await prefs.clear();
                if (mounted) {
                  Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (context) => LoginScreen()),
                    (Route<dynamic> route) => false
                  );
                }
              }, 
              child: const Text("SAIR MESMO ASSIM", style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold))
            )
          ],
        )
      );
    } else {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => LoginScreen()),
          (Route<dynamic> route) => false
        );
      }
    }
  }

  Future<void> _carregarDados({bool checarProximo = false}) async {
    setState(() => isLoading = true);
    try {
      final dados = await ApiService().getUnidadesLocais();
      final blocosUnicos = dados.map((u) => u['bloco_nome'].toString()).toSet().toList();
      blocosUnicos.sort();

      if (mounted) {
        setState(() {
          _todasUnidades = dados;
          _blocos = blocosUnicos;
          isLoading = false;
        });

        if (checarProximo && _unidadeSelecionada != null) {
          _verificarConclusaoUnidade();
        }
      }
    } catch (e) {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _baixarCargaDoPredio() async {
    setState(() => isLoading = true);
    bool sucesso = await ApiService().baixarCargaDoServidor(widget.user['tenant_id']);
    
    if (sucesso) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Prédio atualizado com sucesso! Pronto para modo offline."), backgroundColor: Colors.green));
      await _carregarDados();
    } else {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Aguardando melhor sinal para atualizar o prédio."), backgroundColor: Colors.orange));
      setState(() => isLoading = false);
    }
  }

  Future<void> _sincronizarAutomaticamente() async {
    try {
      int quantidadeEnviada = await ApiService().sincronizarPendenciasOffline(widget.user['tenant_id']);
      if (quantidadeEnviada > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("🔄 Auto-Sync: $quantidadeEnviada foto(s) enviada(s)!"), backgroundColor: Colors.green)
        );
        _carregarDados();
      }
    } catch (e) {}
  }

  // >>> A NOVA LÓGICA DE SINCRONIZAÇÃO MANUAL (SEM ERRO FALSO) <<<
  Future<void> _sincronizarManual() async {
    setState(() => isLoading = true);
    
    // 1. Checa a fila primeiro
    final pendentesAntes = await ApiService().dbHelper.buscarPendentes();
    
    if (pendentesAntes.isEmpty) {
      // Se não tem nada para enviar, avisa e aborta
      setState(() => isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Tudo limpo! Nenhuma foto pendente no telefone."), backgroundColor: Colors.blue)
        );
      }
      return;
    }

    // 2. Se tem pendência, avisa que começou e tenta enviar
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Sincronizando ${pendentesAntes.length} foto(s)..."), backgroundColor: Colors.orange)
      );
    }

    int enviados = await ApiService().sincronizarPendenciasOffline(widget.user['tenant_id']);
    
    if (mounted) {
      setState(() => isLoading = false);
      if (enviados > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("✅ Sucesso: $enviados foto(s) enviada(s)!"), backgroundColor: Colors.green)
        );
        _carregarDados(checarProximo: true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Sinal instável. O app tentará novamente em breve."), backgroundColor: Colors.red)
        );
      }
    }
  }

  void _verificarConclusaoUnidade() {
    final relogiosDoApto = _todasUnidades.where((u) => 
      u['bloco_nome'] == _blocoSelecionado && 
      (u['andar'] ?? 'Térreo') == _andarSelecionado && 
      u['identificacao'].toString() == _unidadeSelecionada
    ).toList();

    bool todosLidos = relogiosDoApto.isNotEmpty && relogiosDoApto.every((r) => r['valor_lido'] != null || r['status_cor'] == 'amarelo');

    if (todosLidos) {
      final todasAsUnidadesDoAndar = _todasUnidades.where((u) => u['bloco_nome'] == _blocoSelecionado && (u['andar'] ?? 'Térreo') == _andarSelecionado).toList();
      final aptosUnicos = todasAsUnidadesDoAndar.map((u) => u['identificacao'].toString()).toSet().toList();
      aptosUnicos.sort((a, b) => a.compareTo(b));
      
      int indexAtual = aptosUnicos.indexOf(_unidadeSelecionada!);

      if (indexAtual >= 0 && indexAtual < aptosUnicos.length - 1) {
        String proximoApto = aptosUnicos[indexAtual + 1];
        _mostrarDialogoProximaUnidade(proximoApto);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Andar finalizado!"), backgroundColor: Colors.blue));
        setState(() => _unidadeSelecionada = null);
      }
    }
  }

  void _mostrarDialogoProximaUnidade(String proximoApto) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Column(
          children: [
            Icon(Icons.check_circle, color: Colors.green, size: 60),
            SizedBox(height: 10),
            Text("Unidade Concluída!", style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
          ]
        ),
        content: Text("Deseja ir direto para o Apto $proximoApto?", textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _unidadeSelecionada = null;
                _andarSelecionado = null;
                _blocoSelecionado = null;
              });
            },
            child: const Text("VOLTAR AO INÍCIO", style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold))
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue[900], padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10)),
            onPressed: () {
              Navigator.pop(ctx);
              Future.delayed(const Duration(milliseconds: 100), () {
                if(mounted) setState(() => _unidadeSelecionada = proximoApto);
              });
            },
            child: const Text("IR PARA O PRÓXIMO", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          )
        ]
      )
    );
  }

  void _voltarNivel() {
    setState(() {
      if (_unidadeSelecionada != null) {
        _unidadeSelecionada = null;
      } else if (_andarSelecionado != null) {
        _andarSelecionado = null;
      } else if (_blocoSelecionado != null) {
        _blocoSelecionado = null;
      } else if (_condominioSelecionado) {
        _condominioSelecionado = false;
      }
    });
  }

  String _formatarAndar(String andarRaw) {
    String limpo = andarRaw.trim();
    if (limpo.toLowerCase() == 'térreo' || limpo.toLowerCase() == 'terreo') {
      return 'Térreo';
    }
    int? numero = int.tryParse(limpo.replaceAll(RegExp(r'[^0-9]'), ''));
    if (numero != null) {
      return "${numero}º Andar";
    }
    return limpo.toUpperCase();
  }

  Widget _buildListaCondominios() {
    String nomeCondominio = "CARREGANDO DADOS...";
    if (_nomeCondominioCachado.isNotEmpty) {
      nomeCondominio = _nomeCondominioCachado.toUpperCase();
    } else if (_todasUnidades.isNotEmpty && _todasUnidades.first['condominio_nome'] != null) {
      nomeCondominio = _todasUnidades.first['condominio_nome'].toString().toUpperCase();
    } else if (widget.user['tenant_nome'] != null && widget.user['tenant_nome'].toString().trim().isNotEmpty) {
      nomeCondominio = widget.user['tenant_nome'].toString().toUpperCase();
    }

    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Card(
          color: Colors.white, elevation: 4, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          child: ListTile(
            contentPadding: const EdgeInsets.all(20),
            leading: Icon(Icons.location_city, color: Colors.blue[900], size: 45),
            title: Text(nomeCondominio, style: TextStyle(color: Colors.blue[900], fontWeight: FontWeight.bold, fontSize: 20)),
            subtitle: const Text("Toque para acessar os blocos e torres", style: TextStyle(color: Colors.grey)),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey, size: 30),
            onTap: () => setState(() => _condominioSelecionado = true),
          ),
        )
      ],
    );
  }

  Widget _buildListaBlocos() {
    return ListView.builder(
      itemCount: _blocos.length,
      itemBuilder: (ctx, i) {
        String nomeBloco = _blocos[i];
        if (!nomeBloco.toLowerCase().contains("bloco")) nomeBloco = "Bloco $nomeBloco";
        
        return Card(
          color: Colors.white, margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: ListTile(
            leading: Icon(Icons.apartment, color: Colors.blue[900], size: 30),
            title: Text(nomeBloco, style: TextStyle(color: Colors.blue[900], fontWeight: FontWeight.bold, fontSize: 18)),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => setState(() => _blocoSelecionado = _blocos[i]),
          ),
        );
      },
    );
  }

  Widget _buildListaAndares() {
    final unidadesDoBloco = _todasUnidades.where((u) => u['bloco_nome'] == _blocoSelecionado).toList();
    final andaresUnicos = unidadesDoBloco.map((u) => u['andar']?.toString() ?? 'Térreo').toSet().toList();

    andaresUnicos.sort((a, b) {
      int extrairNumero(String andar) {
        String limpo = andar.toLowerCase();
        if (limpo.contains('térreo') || limpo.contains('terreo')) return 0;
        final regex = RegExp(r'\d+');
        final match = regex.firstMatch(andar);
        return match != null ? int.parse(match.group(0)!) : 999;
      }
      return extrairNumero(a).compareTo(extrairNumero(b));
    });

    return ListView.builder(
      itemCount: andaresUnicos.length,
      itemBuilder: (ctx, i) {
        final andar = andaresUnicos[i];
        final qtd = unidadesDoBloco.where((u) => (u['andar'] ?? 'Térreo') == andar).length;
        final andarExibicao = _formatarAndar(andar);
        
        return Card(
          color: Colors.white, margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: ListTile(
            leading: Icon(Icons.layers, color: Colors.orange[800], size: 30),
            title: Text(andarExibicao, style: TextStyle(color: Colors.blue[900], fontWeight: FontWeight.bold, fontSize: 16)),
            subtitle: Text("$qtd medidores neste piso", style: const TextStyle(color: Colors.grey)),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => setState(() => _andarSelecionado = andar),
           ),
        );
      },
    );
  }

  Widget _buildListaApartamentos() {
    final relogiosDoAndar = _todasUnidades.where((u) => 
      u['bloco_nome'] == _blocoSelecionado && (u['andar'] ?? 'Térreo') == _andarSelecionado
    ).toList();
    final aptosUnicos = relogiosDoAndar.map((u) => u['identificacao'].toString()).toSet().toList();
    aptosUnicos.sort((a, b) => a.compareTo(b));

    return ListView.builder(
      itemCount: aptosUnicos.length,
      itemBuilder: (ctx, i) {
        final apto = aptosUnicos[i];
        final relogiosDesteApto = relogiosDoAndar.where((r) => r['identificacao'].toString() == apto).toList();
        
        final qtdLidos = relogiosDesteApto.where((r) => r['valor_lido'] != null || r['status_cor'] == 'amarelo').length;
        final total = relogiosDesteApto.length;
        
        Color corStatus = Colors.red;
        if (qtdLidos == total) corStatus = Colors.green;
        else if (qtdLidos > 0) corStatus = Colors.amber;

        return Card(
          color: Colors.white, margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: ListTile(
            leading: Container(
              width: 40, height: 40,
              decoration: BoxDecoration(color: corStatus.withOpacity(0.2), shape: BoxShape.circle),
              child: Icon(Icons.meeting_room, color: corStatus),
            ),
            title: Text("Apto $apto", style: TextStyle(color: Colors.blue[900], fontWeight: FontWeight.bold, fontSize: 18)),
            subtitle: Text("$qtdLidos de $total relógios lidos", style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => setState(() => _unidadeSelecionada = apto),
          ),
        );
      },
    );
  }

  Widget _buildListaRelogiosDoApto() {
    final relogios = _todasUnidades.where((u) => 
      u['bloco_nome'] == _blocoSelecionado && 
      (u['andar'] ?? 'Térreo') == _andarSelecionado && 
      u['identificacao'].toString() == _unidadeSelecionada
    ).toList();

    return ListView.builder(
      itemCount: relogios.length,
      itemBuilder: (ctx, i) {
        final item = relogios[i];
        
        Color corBolinha = Colors.red;
        if (item['status_cor'] == 'verde' || item['valor_lido'] != null) corBolinha = Colors.green;
        if (item['status_cor'] == 'amarelo') corBolinha = Colors.amber;

        String tipo = item['tipo_medidor']?.toString().toUpperCase() ?? 'MEDIDOR';
        
        IconData icone = Icons.speed;
        if (tipo.contains('FRIO') || tipo.contains('FRIA')) icone = Icons.water_drop;
        if (tipo.contains('QUENTE')) icone = Icons.local_fire_department;
        if (tipo.contains('GÁS') || tipo.contains('GAS')) icone = Icons.propane;

        int casasDecimais = item['digitos_vermelhos'] ?? 3;
        String valorExibicao = 'Aguardando foto';
        
        if (item['valor_lido'] != null) {
          double? valParsed = double.tryParse(item['valor_lido'].toString());
          if (valParsed != null) {
            valorExibicao = 'Valor: ${valParsed.toStringAsFixed(casasDecimais).replaceAll('.', ',')}';
          } else {
            valorExibicao = 'Valor: ${item['valor_lido'].toString().replaceAll('.', ',')}';
          }
        }

        return Card(
          color: Colors.white, margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: ListTile(
            leading: Icon(icone, color: corBolinha, size: 35),
            title: Text(tipo, style: TextStyle(color: Colors.blue[900], fontWeight: FontWeight.bold, fontSize: 16)),
            subtitle: Text(valorExibicao, style: const TextStyle(color: Colors.grey)),
            trailing: Icon(Icons.camera_alt, color: Colors.blue[900]),
            onTap: () {
              Map<String, dynamic> unidadeEditavel = Map<String, dynamic>.from(item);
              unidadeEditavel['tenant_id'] = widget.user['tenant_id'];

              Map medidorData = {
                'id': item['medidor_id'],
                'tipo_medidor': tipo,
                'leitura_anterior': item['leitura_anterior'] ?? '0.0',
                'digitos_vermelhos': casasDecimais
              };

              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => LeituraScreen(unidade: unidadeEditavel, medidor: medidorData))
              ).then((_) {
                if(mounted) _carregarDados(checarProximo: true);
              });
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    String tituloApp = "CondoLogic";
    String blocoFormatado = _blocoSelecionado ?? "";
    if (!blocoFormatado.toLowerCase().contains("bloco") && blocoFormatado.isNotEmpty) {
      blocoFormatado = "Bloco $blocoFormatado";
    }

    if (_condominioSelecionado) tituloApp = "Blocos / Torres";
    if (_blocoSelecionado != null) tituloApp = blocoFormatado;
    if (_andarSelecionado != null) tituloApp = "$blocoFormatado - ${_formatarAndar(_andarSelecionado!)}";
    if (_unidadeSelecionada != null) tituloApp = "Apto $_unidadeSelecionada - $blocoFormatado";

    bool mostrarBotaoVoltar = _condominioSelecionado || _blocoSelecionado != null;

    return Scaffold(
      backgroundColor: Colors.blue[50],
      appBar: AppBar(
        title: Text(tituloApp, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: Colors.blue[900],
        iconTheme: const IconThemeData(color: Colors.white),
        leading: mostrarBotaoVoltar ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: _voltarNivel) : null,
        actions: [
          IconButton(
            icon: const Icon(Icons.sync, color: Colors.white),
            tooltip: "Sincronizar Manualmente",
            onPressed: _sincronizarManual,
          ),
          IconButton(
            icon: const Icon(Icons.cloud_download, color: Colors.greenAccent),
            tooltip: "Baixar Carga do Prédio",
            onPressed: _baixarCargaDoPredio,
          ),
          IconButton(
            icon: const Icon(Icons.exit_to_app, color: Colors.redAccent),
            tooltip: "Sair do Sistema",
            onPressed: _fazerLogout,
          )
        ],
      ),
      body: isLoading
        ? Center(child: CircularProgressIndicator(color: Colors.blue[900]))
        : RefreshIndicator(
            onRefresh: () => _baixarCargaDoPredio(),
            color: Colors.blue[900],
            child: _unidadeSelecionada != null
              ? _buildListaRelogiosDoApto()
              : _andarSelecionado != null
                ? _buildListaApartamentos()
                : _blocoSelecionado != null
                  ? _buildListaAndares()
                  : _condominioSelecionado
                    ? _buildListaBlocos()
                    : _buildListaCondominios()
          ),
    );
  }
}