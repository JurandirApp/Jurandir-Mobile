// Conexões com IA do bar (servidor `/establishment/ai-connections`): endereço
// do conector, assistentes conectados (Claude/ChatGPT/Gemini) e histórico do
// que eles alteraram. Desconectar tira o acesso na hora.

DateTime? _dt(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

class AiConnection {
  final String id;
  final String clientName;
  final DateTime createdAt;
  final DateTime? lastUsedAt;
  final DateTime? revokedAt;
  const AiConnection({
    required this.id,
    required this.clientName,
    required this.createdAt,
    this.lastUsedAt,
    this.revokedAt,
  });

  factory AiConnection.fromJson(Map<String, dynamic> j) => AiConnection(
        id: (j['id'] as String?) ?? '',
        clientName: (j['clientName'] as String?) ?? '',
        createdAt: _dt(j['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
        lastUsedAt: _dt(j['lastUsedAt']),
        revokedAt: _dt(j['revokedAt']),
      );
}

class AiAuditEntry {
  final String tool;
  final String summary;
  final String clientName;
  final DateTime createdAt;
  const AiAuditEntry({required this.tool, required this.summary, required this.clientName, required this.createdAt});

  factory AiAuditEntry.fromJson(Map<String, dynamic> j) => AiAuditEntry(
        tool: (j['tool'] as String?) ?? '',
        summary: (j['summary'] as String?) ?? '',
        clientName: (j['clientName'] as String?) ?? '',
        createdAt: _dt(j['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      );
}

class AiConnectionsData {
  final String connectorUrl;
  final List<AiConnection> connections;
  final List<AiAuditEntry> audit;
  const AiConnectionsData({required this.connectorUrl, required this.connections, required this.audit});

  List<AiConnection> get active => connections.where((c) => c.revokedAt == null).toList();
  List<AiConnection> get revoked => connections.where((c) => c.revokedAt != null).toList();

  factory AiConnectionsData.fromJson(Map<String, dynamic> j) => AiConnectionsData(
        connectorUrl: (j['connectorUrl'] as String?) ?? '',
        connections: ((j['connections'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(AiConnection.fromJson)
            .toList(),
        audit: ((j['audit'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(AiAuditEntry.fromJson)
            .toList(),
      );
}
