import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:resonate/features/rooms/data/alpha_api_client.dart';

class FounderAdminPage extends StatefulWidget {
  const FounderAdminPage({super.key});

  @override
  State<FounderAdminPage> createState() => _FounderAdminPageState();
}

class _FounderAdminPageState extends State<FounderAdminPage> {
  final _username = TextEditingController();
  final _gold = TextEditingController(text: '0');
  final _crystal = TextEditingController(text: '0');
  final _reason = TextEditingController();
  int _plusDays = 0;
  bool _busy = false;
  String? _message;
  bool _success = false;

  @override
  void dispose() {
    _username.dispose();
    _gold.dispose();
    _crystal.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _grant() async {
    final username = _username.text.trim().replaceFirst(RegExp(r'^@'), '');
    final gold = int.tryParse(_gold.text.trim());
    final crystal = int.tryParse(_crystal.text.trim());
    if (username.isEmpty || gold == null || crystal == null ||
        gold < 0 || crystal < 0 || (gold == 0 && crystal == 0 && _plusDays == 0)) {
      setState(() { _message = 'Kullanıcı adı gir ve en az bir ödül belirle.'; _success = false; });
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final result = await AlphaApiClient(auth: FirebaseAuth.instance).grantAdminBenefits(
        targetUsername: username, gold: gold, crystal: crystal, plusDays: _plusDays,
        reason: _reason.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _success = true;
        _message = 'İşlem tamamlandı. Yeni gold: ${result['goldBalance']}, crystal: ${result['crystalBalance']}.';
        _username.clear(); _gold.text = '0'; _crystal.text = '0'; _reason.clear(); _plusDays = 0;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _success = false; _message = error.toString(); });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF17324A);
    const blue = Color(0xFF079FE8);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8FC),
      appBar: AppBar(
        title: const Text('ALPHA Kurucu Paneli'),
        backgroundColor: Colors.white,
        foregroundColor: navy,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF079FE8), Color(0xFF087DBD)]),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 34),
              SizedBox(height: 8),
              Text('Kurucu yetkileri', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold)),
              SizedBox(height: 4),
              Text('Kullanıcılara sunucu üzerinden gold, crystal ve Plus tanımla.', style: TextStyle(color: Colors.white)),
            ]),
          ),
          const SizedBox(height: 20),
          _field(_username, 'Hedef kullanıcının kullanıcı adı', Icons.person_search),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _field(_gold, 'Gold miktarı', Icons.monetization_on, numeric: true)),
            const SizedBox(width: 12),
            Expanded(child: _field(_crystal, 'Crystal miktarı', Icons.diamond, numeric: true)),
          ]),
          const SizedBox(height: 18),
          const Text('Plus üyelik süresi', style: TextStyle(color: navy, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: _plusDays,
            decoration: InputDecoration(
              filled: true, fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Plus verme')),
              DropdownMenuItem(value: 7, child: Text('7 gün')),
              DropdownMenuItem(value: 30, child: Text('30 gün')),
              DropdownMenuItem(value: 90, child: Text('90 gün')),
              DropdownMenuItem(value: 365, child: Text('365 gün')),
              DropdownMenuItem(value: 3650, child: Text('10 yıl')),
            ],
            onChanged: (value) => setState(() => _plusDays = value ?? 0),
          ),
          const SizedBox(height: 12),
          _field(_reason, 'İşlem açıklaması (isteğe bağlı)', Icons.notes),
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _busy ? null : _grant,
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.card_giftcard),
              label: Text(_busy ? 'İşleniyor...' : 'Ödülleri tanımla'),
              style: ElevatedButton.styleFrom(backgroundColor: blue, foregroundColor: Colors.white),
            ),
          ),
          if (_message != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _success ? const Color(0xFFE7F8EF) : const Color(0xFFFFEEEE),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(_message!, style: TextStyle(color: _success ? Colors.green.shade800 : Colors.red.shade800)),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Güvenlik: Ödül verme işlemi yalnızca sunucuda doğrulanan kurucu hesabıyla çalışır. Her işlem adminAuditLogs kaydına yazılır. Hedef kullanıcıyı kullanıcı adıyla bul; UID sunucuda çözülür.',
            style: TextStyle(color: Color(0xFF617487), fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController controller, String label, IconData icon, {bool numeric = false}) {
    return TextField(
      controller: controller,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: const Color(0xFF079FE8)),
        filled: true, fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      ),
    );
  }
}
