import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../auth.dart';
import '../models/rental.dart';
import '../services/rental_service.dart';
import '../services/librarian_service.dart';
import '../services/user_service.dart';
import '../widgets/book_cover.dart';
import '../widgets/responsive_shell.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    this.showBack = true,
    this.embedded = false,
    this.shareActivityLoader,
    this.onShareActivityChanged,
  });

  final bool showBack;

  /// True when shown inside ResponsiveShell, which supplies the app bar.
  final bool embedded;

  /// Optional override for loading the user's `shareActivity` preference.
  final Future<bool> Function(String uid)? shareActivityLoader;

  /// Optional override for saving the user's `shareActivity` preference.
  final Future<void> Function(String uid, bool shareActivity)?
  onShareActivityChanged;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  bool _isOffline = false;
  bool _shareActivity = true;
  bool _shareActivityLoaded = false;
  bool _savingPrivacy = false;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  // Created once, so selecting a calendar day does not reload everything.
  late final Future<String?> _libraryId;
  late final Stream<List<Rental>> _rentals;
  final Map<String, Future<String>> _libraryNames = {};

  DateTime _normalize(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    final user = Auth().currentUser;
    _libraryId = user != null
        ? LibrarianService.getLibraryIdByUid(user.uid)
        : Future.value(null);
    _rentals = user != null
        ? RentalService.getUserRentals(user.uid)
        : const Stream.empty();
    _loadShareActivity(user?.uid);
    _listenConnectivity();
  }

  Future<void> _loadShareActivity(String? uid) async {
    if (uid == null) {
      _shareActivityLoaded = true;
      return;
    }
    try {
      final loader = widget.shareActivityLoader ?? UserService.getShareActivity;
      final value = await loader(uid);
      if (!mounted) return;
      setState(() {
        _shareActivity = value;
        _shareActivityLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _shareActivityLoaded = true);
    }
  }

  Future<void> _toggleShareActivity(bool nextValue) async {
    final uid = Auth().currentUser?.uid;
    if (uid == null || _savingPrivacy) return;

    final previous = _shareActivity;
    setState(() {
      _shareActivity = nextValue;
      _savingPrivacy = true;
    });

    try {
      if (widget.onShareActivityChanged != null) {
        await widget.onShareActivityChanged!(uid, nextValue);
      } else {
        await UserService.setShareActivity(uid: uid, shareActivity: nextValue);
      }
      if (!mounted) return;
      setState(() => _savingPrivacy = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _shareActivity = previous;
        _savingPrivacy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update privacy setting. Try again.'),
        ),
      );
    }
  }

  Future<void> _listenConnectivity() async {
    final connectivity = Connectivity();
    _connectivitySub = connectivity.onConnectivityChanged.listen(_setOffline);
    _setOffline(await connectivity.checkConnectivity());
  }

  void _setOffline(List<ConnectivityResult> results) {
    final offline = results.isEmpty || results.first == ConnectivityResult.none;
    if (mounted && _isOffline != offline) {
      setState(() => _isOffline = offline);
    }
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }

  Future<String> _libraryName(String libraryId) {
    return _libraryNames.putIfAbsent(libraryId, () async {
      final doc = await FirebaseFirestore.instance
          .collection('libraries')
          .doc(libraryId)
          .get();
      final name = (doc.data()?['name'] as String?)?.trim();
      return name != null && name.isNotEmpty ? name : 'Unknown library';
    });
  }

  @override
  Widget build(BuildContext context) {
    final body = SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1150),
          child: _buildContent(),
        ),
      ),
    );

    if (widget.embedded) return body;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        centerTitle: true,
        leading: widget.showBack
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
                onPressed: () => Navigator.pop(context),
              )
            : null,
      ),
      body: body,
    );
  }

  Widget _buildContent() {
    return FutureBuilder<String?>(
      future: _libraryId,
      builder: (context, snapshot) {
        final libId = snapshot.data;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isOffline) _buildOfflineBanner(),
            _buildUsernameCard(),
            const SizedBox(height: 20),
            if (libId != null)
              _buildLibraryCard(libId)
            else ...[
              if (Auth().currentUser != null) ...[
                _buildPrivacyCard(),
                const SizedBox(height: 20),
              ],
              _buildRentalsAndCalendar(),
            ],
          ],
        );
      },
    );
  }

  Widget _buildOfflineBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.orange.shade700.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Row(
        children: [
          Icon(Icons.cloud_off, color: Colors.white),
          SizedBox(width: 8),
          Text(
            'Offline mode',
            style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _panel(Widget child) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  Widget _buildUsernameCard() {
    final scheme = Theme.of(context).colorScheme;
    final user = Auth().currentUser;

    return _panel(
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Username',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  user?.email?.split('@').first ?? 'User',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.person,
              size: 30,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrivacyCard() {
    final scheme = Theme.of(context).colorScheme;
    return _panel(
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text(
          'Share reading activity',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          'Hide your borrowed books and reviews from friends. Recommendations still work.',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
        secondary: Icon(
          _shareActivity ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          color: scheme.primary,
        ),
        value: _shareActivity,
        onChanged: (!_shareActivityLoaded || _savingPrivacy)
            ? null
            : _toggleShareActivity,
      ),
    );
  }

  Widget _buildLibraryCard(String libraryId) {
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Assigned Library',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 8),
          FutureBuilder<String>(
            future: _libraryName(libraryId),
            builder: (context, snap) => Text(
              snap.data ??
                  (snap.hasError ? 'Unknown library' : 'Loading library...'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRentalsAndCalendar() {
    return StreamBuilder<List<Rental>>(
      stream: _rentals,
      builder: (context, snapshot) {
        final isDesktop = ResponsiveBreakpoints.isDesktop(context);
        final rentals = snapshot.data ?? const <Rental>[];
        final events = <DateTime, List<Rental>>{};
        for (final r in rentals) {
          events.putIfAbsent(_normalize(r.dueDate), () => []).add(r);
        }

        final list = _panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'List of rented books',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 16),
              SizedBox(
                // Roughly the calendar's height when the two sit side by side.
                height: isDesktop ? 320 : 200,
                child: _buildRentalList(snapshot),
              ),
            ],
          ),
        );
        final calendar = _buildCalendar(events);

        if (isDesktop) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: list),
              const SizedBox(width: 20),
              Expanded(child: calendar),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [list, const SizedBox(height: 20), calendar],
        );
      },
    );
  }

  Widget _buildRentalList(AsyncSnapshot<List<Rental>> snapshot) {
    final muted = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

    if (Auth().currentUser == null) {
      return Center(child: Text('Please log in to view rentals', style: muted));
    }
    if (snapshot.hasError) {
      return Center(
        child: Text(
          'Error loading rentals',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      );
    }
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }
    final rentals = snapshot.data ?? const <Rental>[];
    if (rentals.isEmpty) {
      return Center(child: Text('No rented books yet', style: muted));
    }

    return ListView.builder(
      itemCount: rentals.length,
      itemBuilder: (context, index) {
        final rental = rentals[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                SizedBox(
                  width: 50,
                  height: 75,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: BookCover(
                      url: rental.bookCoverUrl,
                      iconSize: 20,
                      offlineCache: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rental.bookTitle,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Due: ${rental.dueDate.toString().split(' ')[0]}',
                        style: muted.copyWith(fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      if (rental.libraryId != null)
                        _fromLibrary(
                          rental.libraryId!,
                          muted.copyWith(fontSize: 12),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _fromLibrary(String libraryId, [TextStyle? style]) {
    return FutureBuilder<String>(
      future: _libraryName(libraryId),
      builder: (context, snap) => Text(
        snap.hasData
            ? 'From: ${snap.data}'
            : (snap.hasError ? 'From: Unknown library' : 'Library: loading...'),
        style: style,
      ),
    );
  }

  Widget _buildCalendar(Map<DateTime, List<Rental>> events) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _selectedDay == null
        ? const <Rental>[]
        : events[_normalize(_selectedDay!)] ?? const <Rental>[];

    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Calendar',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 8),
          // TableCalendar fills the width of this panel.
          TableCalendar<Rental>(
            firstDay: DateTime.utc(2010, 1, 1),
            lastDay: DateTime.utc(2035, 12, 31),
            focusedDay: _focusedDay,
            rowHeight: 40,
            availableCalendarFormats: const {CalendarFormat.month: 'Month'},
            selectedDayPredicate: (day) =>
                _selectedDay != null && isSameDay(_selectedDay, day),
            onDaySelected: (selectedDay, focusedDay) {
              setState(() {
                _selectedDay = selectedDay;
                _focusedDay = focusedDay;
              });
            },
            onPageChanged: (focusedDay) => _focusedDay = focusedDay,
            eventLoader: (day) => events[_normalize(day)] ?? const [],
            calendarStyle: CalendarStyle(
              markerDecoration: BoxDecoration(
                color: scheme.tertiary,
                shape: BoxShape.circle,
              ),
              todayDecoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              todayTextStyle: TextStyle(color: scheme.onPrimaryContainer),
              selectedDecoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
              selectedTextStyle: TextStyle(color: scheme.onPrimary),
              weekendTextStyle: TextStyle(color: scheme.onSurfaceVariant),
              outsideDaysVisible: false,
            ),
            headerStyle: const HeaderStyle(
              formatButtonVisible: false,
              titleCentered: true,
            ),
          ),
          if (selected.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'Selected day',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            for (final rental in selected)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.book),
                  title: Text(rental.bookTitle),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Due: ${_normalize(rental.dueDate).toString().split(' ')[0]}',
                      ),
                      if (rental.libraryId != null)
                        _fromLibrary(rental.libraryId!),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
