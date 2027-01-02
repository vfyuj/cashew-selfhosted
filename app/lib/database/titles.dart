// One title instead of a title and a note, and attachments as their own rows.
//
// The server converts a stored household once (schema 8) and the app converts
// the older files it imports. Both must give the same answer, so this file is
// kept identical in the two packages:
//   server/lib/src/ledger/titles.dart
//   app/lib/database/titles.dart
// server/test/fixtures/titles.json holds the examples both are checked against.

/// What the app itself wrote as the title and note of a transfer or a balance
/// correction, in every language it has shipped in.
const _transferTitles = {
  'Aktarmak',
  'Chuyển ra',
  'Chuyển vào',
  'Ilipat mula sa',
  'Ilipat sa',
  'Kuhamisha',
  'Overbrengen in',
  'Overbrengen van',
  'Overfør fra',
  'Overfør til',
  'Overførsel ind',
  'Overførsel ud',
  'Pemindahan dari',
  'Pindahkan ke',
  'Prevod do',
  'Prevod z',
  'Přenos z',
  'Převést do',
  'Siirto jstk',
  'Siirtyä jhk',
  'Transfer In',
  'Transfer Out',
  'Transfer dari',
  'Transfer de la',
  'Transfer ke',
  'Transfer przychodzący',
  'Transfer wychodzący',
  'Transfer în',
  'Transferir a',
  'Transferir de',
  'Transfert à partir de',
  'Transferência para',
  'Transférer dans',
  'Trasferire in',
  'Trasferito da',
  'Uhamisho kutoka',
  'Áthelyezés',
  'Átkönyvelés',
  'Överföra från och med',
  'Överföra till',
  'Übertragen in',
  'Übertragen von',
  'Μεταφέρω από',
  'Μεταφέρω σε',
  'Перевод входящий',
  'Перевод исходящий',
  'Перенести в',
  'Перенести з',
  'Перенос в',
  'Перенос из',
  'Пренос из',
  'Пренос у',
  'Прехвърлете',
  'Прехвърляне в',
  'להעביר ל',
  'להעביר מ',
  'انتقال از',
  'انتقال به',
  'تحويل إلى',
  'تحويل من',
  'سے منتقلی',
  'میں منتقلی',
  'इससे स्थानांतरित करें',
  'पासून हस्तांतरण',
  'मध्ये हस्तांतरण',
  'स्थानांतरित करना',
  'থেকে স্থানান্তর',
  'স্থানান্তর',
  'પ્રવેશ',
  'માંથી બદલી',
  'இருந்து இடமாற்றம்',
  'மாற்றவும்',
  'నుండి బదిలీ',
  'లోకి బదిలీ చేయండి',
  'കൈമാറുക',
  'നിന്ന് കൈമാറുക',
  'ถ่ายโอน',
  'ถ่ายโอนจาก',
  '入金',
  '出金',
  '迁入',
  '迁出',
  '遷入',
  '遷出',
  '전송',
};
const _transferNotes = {
  'Aktarılan bakiye',
  'Baki yang dipindahkan',
  'Balanço transferido',
  'Inilipat na balanse',
  'Overført balanse',
  'Overført saldo',
  'Overgedragen saldo',
  'Przeniesiony saldo',
  'Převedené částky',
  'Saldo transferido',
  'Saldo trasferito',
  'Saldo yang ditransfer',
  'Siirretty saldo',
  'Sold transferat',
  'Solde transféré',
  'Transferred Balance',
  'Usawa uliohamishwa',
  'Zostatok prevodov',
  'Átvitt egyenleg',
  'Överförd balans',
  'Übertragter Saldo',
  'Đã chuyển số dư',
  'Μεταφερόμενο υπόλοιπο',
  'Баланс переведён',
  'Кошти переказано',
  'Переданный баланс',
  'Пренети баланс',
  'Прехвърлен баланс',
  'מאזן מועבר',
  'الرصيد المُحول',
  'تعادل منتقل شده',
  'منتقلی توازن',
  'हस्तांतरित शिल्लक',
  'हस्तांतरित शेष',
  'স্থানান্তর ভারসাম্য',
  'તબદીલી કરેલ સિલક',
  'மாற்றப்பட்ட இருப்பு',
  'బదిలీ చేయబడిన బ్యాలెన్స్',
  'കൈമാറ്റം ചെയ്ത ബാലൻസ്',
  'ยอดเงินโอน',
  '已轉帳餘額',
  '已转账余额',
  '振替済残高',
  '양도 된 잔액',
};
const _correctionNotes = {
  'Aktualizovaný celkový zůstatek',
  'Balanço total atualizado',
  'Bijgewerkt totaal saldo',
  'Celkový zostatok upravený',
  'Frissített teljes egyenleg',
  'Güncellenmiş Toplam Bakiye',
  'Jumlah baki yang dikemas kini',
  'Kontostand aktualisiert',
  'Kusasishwa jumla ya usawa',
  'Nai -update na kabuuang balanse',
  'Oppdatert total balanse',
  'Päivitetty kokonaisvara',
  'Saldo aggiornato',
  'Saldo total actualizado',
  'Saldo total yang diperbarui',
  'Samlet saldo opdateret',
  'Sold total actualizat',
  'Solde total mis à jour',
  'Updated Total Balance',
  'Uppdaterad totalbalans',
  'Zaktualizowano całkowitą saldo',
  'Đã cập nhật tổng số dư',
  'Ενημερωμένο συνολικό υπόλοιπο',
  'Ажурирано укупни биланс',
  'Актуализиран общ баланс',
  'Загальний баланс оновлено',
  'Обновленный общий баланс',
  'Общий баланс обновлён',
  'יתרה בסך הכל מעודכן',
  'اپ ڈیٹ کل بیلنس',
  'تعادل کل به روز شده',
  'تم تحديث الرصيد الكلي',
  'अद्यतन कुल शेष',
  'अद्यतनित एकूण शिल्लक',
  'মোট ভারসাম্য আপডেট হয়েছে',
  'અપડેટ કુલ સંતુલન',
  'மொத்த இருப்பு புதுப்பிக்கப்பட்டது',
  'మొత్తం బ్యాలెన్స్ నవీకరించబడింది',
  'മൊത്തം ബാലൻസ് അപ്ഡേറ്റുചെയ്തു',
  'อัปเดตยอดคงเหลือทั้งหมด',
  '已更新总余额',
  '更新された合計残高',
  '更新的總餘額',
  '총 잔액을 업데이트했습니다',
};

/// An uploaded file is always stored under the moment it was added. Any other
/// link is the user's own text and stays in the title.
final _attachment = RegExp(
    r'https?://[^\s]+?/attachments/(\d{4}-\d{2}-\d{2}-\d{6}-[A-Za-z0-9._-]*[A-Za-z0-9_-])');

const balanceCategory = '0';

/// Merges the note of every row in [transactions] into its name, in place, and
/// returns the attachment rows found in the notes. Amounts, dates, accounts and
/// links between rows are never touched. Running it again changes nothing.
List<Map<String, dynamic>> convertTitles(
    Iterable<Map<String, dynamic>> transactions, Iterable<String> walletNames) {
  final wallets = walletNames.toSet();
  final attachments = <String, Map<String, dynamic>>{};
  for (final row in transactions) {
    var note = row['note'] as String? ?? '';
    for (final match in _attachment.allMatches(note)) {
      final file = match[1]!;
      final key = '${row['transaction_pk']}:$file';
      attachments[key] = {
        'attachment_pk': key,
        'transaction_fk': row['transaction_pk'],
        'file': file,
        'date_created': row['date_created'],
      };
    }
    note = note.replaceAll(_attachment, '\n');
    var name = row['name'] as String;
    if (row['category_fk'] == balanceCategory) {
      final own = _withoutGenerated(note);
      if (_isGeneratedTitle(name, wallets, own != note)) name = '';
      note = own;
    }
    note = note.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' ').trim();
    if (note.isNotEmpty && note != name.trim()) {
      name = name.trim().isEmpty ? note : '${name.trim()} — $note';
    }
    row['name'] = name;
    row.remove('note');
  }
  return attachments.values.toList();
}

String _withoutGenerated(String note) {
  final lines = note.split('\n');
  if (lines.length < 2) return note;
  final first = lines[0].trim();
  final generated = _transferNotes.contains(first) &&
          RegExp(' [→←] ').hasMatch(lines[1]) ||
      _correctionNotes.contains(first) && lines[1].contains(': ');
  return generated ? lines.skip(2).join('\n') : note;
}

/// "<account> Transfer In". The account may have been renamed since, and then
/// only the note written along with the title can vouch for it.
bool _isGeneratedTitle(String name, Set<String> wallets, bool generatedNote) {
  for (final label in _transferTitles) {
    if (!name.endsWith(' $label')) continue;
    final wallet = name.substring(0, name.length - label.length - 1);
    if (generatedNote || wallets.contains(wallet)) return true;
  }
  return false;
}
