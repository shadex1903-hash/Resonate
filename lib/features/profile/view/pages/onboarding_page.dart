import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:resonate/features/auth/view/widgets/alpha_auth_brand.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:resonate/core/services/media_picker_service.dart';
import 'package:intl/intl.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:resonate/features/auth/view/string_validators.dart';
import 'package:resonate/features/interests/model/interest.dart';
import 'package:resonate/features/interests/view/widgets/interest_selector.dart';
import 'package:resonate/features/profile/model/onboarding_state.dart';
import 'package:resonate/features/profile/viewmodel/onboarding_notifier.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/features/theme/viewmodel/theme_notifier.dart';
import 'package:resonate/routes/route_paths.dart';
import 'package:resonate/utils/debouncer.dart';
import 'package:resonate/utils/enums/log_type.dart';
import 'package:resonate/utils/ui_sizes.dart';
import 'package:resonate/shared/widgets/snackbar.dart';

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _dobController = TextEditingController();
  final _debouncer = Debouncer(milliseconds: 500);
  int _usernameCheckGeneration = 0;

  @override
  void dispose() {
    _usernameController.dispose();
    _dobController.dispose();
    _debouncer.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final path = await ref
        .read(mediaPickerServiceProvider)
        .pickImage(maxHeight: 400, maxWidth: 400);
    if (path == null) return;
    ref.read(onboardingProvider.notifier).setProfileImagePath(path);
  }

  Future<void> _showAvatarOptions() async {
    const seeds = ['Luna', 'Atlas', 'Mira', 'Nova', 'Arin', 'Deniz', 'Ege', 'Ada'];
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Profil fotoğrafı seç', style: Theme.of(sheetContext).textTheme.titleLarge),
              const SizedBox(height: 16),
              SizedBox(
                height: 210,
                child: GridView.builder(
                  itemCount: seeds.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemBuilder: (_, index) {
                    final url = 'https://api.dicebear.com/9.x/adventurer/png?seed=${seeds[index]}&size=160';
                    return InkWell(
                      borderRadius: BorderRadius.circular(48),
                      onTap: () => Navigator.pop(sheetContext, url),
                      child: CircleAvatar(
                        backgroundColor: Theme.of(sheetContext).colorScheme.secondaryContainer,
                        backgroundImage: NetworkImage(url),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.pop(sheetContext, '__gallery__'),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text('Galeriden fotoğraf seç'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    if (selected == '__gallery__') {
      await _pickImage();
    } else {
      ref.read(onboardingProvider.notifier).setSelectedAvatar(selected);
    }
  }

  Future<void> _chooseDate() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1800),
      lastDate: DateTime.now(),
    );
    if (pickedDate != null) {
      _dobController.text = DateFormat("dd-MM-yyyy").format(pickedDate);
    }
  }

  void _onUsernameChanged(String value, AppLocalizations l10n) {
    dismissCustomSnackbar();
    final generation = ++_usernameCheckGeneration;
    final notifier = ref.read(onboardingProvider.notifier);
    notifier.setUsernameAvailable(false);
    if (!value.isValidUsername()) {
      notifier.setUsernameChecking(false);
      return;
    }
    notifier.setUsernameChecking(true);
    _debouncer.run(() async {
      try {
        final available = await notifier
            .isUsernameAvailable(value.trim())
            .timeout(const Duration(seconds: 8));
        if (!mounted || generation != _usernameCheckGeneration) return;
        notifier.setUsernameAvailable(available);
        if (!available) {
          customSnackbar(
            l10n.usernameUnavailable,
            l10n.usernameInvalidOrTaken,
            LogType.error,
            snackbarDuration: 2,
          );
        }
      } catch (error) {
        if (!mounted || generation != _usernameCheckGeneration) return;
        notifier.setUsernameAvailable(false);
        customSnackbar(
          'Kullanıcı adı kontrol edilemedi',
          'Ayrıntı: $error',
          LogType.error,
          snackbarDuration: 3,
        );
      } finally {
        if (mounted && generation == _usernameCheckGeneration) {
          notifier.setUsernameChecking(false);
        }
      }
    });
  }

  void _toggleInterest(Interest interest, AppLocalizations l10n) {
    final accepted = ref
        .read(onboardingProvider.notifier)
        .toggleInterest(interest);
    if (!accepted) {
      customSnackbar(
        l10n.interests,
        l10n.interestLimitReached(Interest.maxSelectable),
        LogType.warning,
        snackbarDuration: 1,
      );
    }
  }

  Future<void> _submit(AppLocalizations l10n) async {
    if (!_formKey.currentState!.validate()) return;
    final view = View.of(context);

    final result = await ref.read(onboardingProvider.notifier).saveProfile(
          name: _usernameController.text.trim(),
          username: _usernameController.text,
          dob: _dobController.text,
          fallbackImageUrl: ref.read(userProfileImagePlaceholderUrlProvider),
        );
    if (!mounted) return;

    switch (result.status) {
      case OnboardingStatus.success:
        customSnackbar(
          l10n.profileCreatedSuccessfully,
          l10n.userProfileCreatedSuccessfully,
          LogType.success,
        );
        SemanticsService.sendAnnouncement(
          view,
          l10n.userProfileCreatedSuccessfully,
          ui.TextDirection.ltr,
        );
        context.go(RoutePaths.tabview);
      case OnboardingStatus.usernameUnavailable:
        customSnackbar(
          l10n.usernameUnavailable,
          l10n.usernameInvalidOrTaken,
          LogType.error,
        );
        SemanticsService.sendAnnouncement(
          view,
          l10n.usernameInvalidOrTaken,
          ui.TextDirection.ltr,
        );
      case OnboardingStatus.invalidUsernameFormat:
        customSnackbar(
          l10n.invalidFormat,
          l10n.usernameAlphanumeric,
          LogType.error,
        );
        SemanticsService.sendAnnouncement(
          view,
          l10n.usernameAlphanumeric,
          ui.TextDirection.ltr,
        );
      case OnboardingStatus.error:
        customSnackbar(l10n.error, result.message ?? '', LogType.error);
        SemanticsService.sendAnnouncement(
          view,
          result.message ?? '',
          ui.TextDirection.ltr,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(onboardingProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF071326),
      resizeToAvoidBottomInset: true,
      appBar: AppBar(toolbarHeight: 0, backgroundColor: const Color(0xFF071326), elevation: 0),
      body: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0B1C38), Color(0xFF071326), Color(0xFF050A17)])),
        padding: EdgeInsets.symmetric(
          vertical: UiSizes.height_20,
          horizontal: UiSizes.width_20,
        ),
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                SizedBox(height: UiSizes.height_20),
                const AlphaAuthBrand(compact: true),
                Text(
                  l10n.completeYourProfile,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: UiSizes.height_30),
                Semantics(
                  label: 'Avatar veya galeriden fotoğraf seç',
                  child: GestureDetector(
                    onTap: _showAvatarOptions,
                    child: CircleAvatar(
                      backgroundColor: const Color(0xFF18304E),
                      backgroundImage: state.profileImagePath != null
                          ? FileImage(File(state.profileImagePath!))
                          : state.selectedAvatarUrl != null
                              ? NetworkImage(state.selectedAvatarUrl!)
                              : NetworkImage(
                                  ref.watch(userProfileImagePlaceholderUrlProvider),
                                ),
                      radius: UiSizes.width_80,
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: CircleAvatar(
                          radius: UiSizes.width_20,
                          backgroundColor: const Color(0xFF6CEBFF),
                          child: Icon(
                            Icons.edit,
                            color: const Color(0xFF071326),
                            size: UiSizes.size_20,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: UiSizes.height_40),
                TextFormField(
                  validator: (value) {
                    if (!value!.hasMinUsernameLength()) {
                      return l10n.usernameCharacterLimit;
                    }
                    if (!value.hasValidUsernameFormat()) {
                      return l10n.usernameInvalidFormat;
                    }
                    return null;
                  },
                  maxLength: 36,
                  controller: _usernameController,
                  onChanged: (value) => _onUsernameChanged(value, l10n),
                  keyboardType: TextInputType.text,
                  autocorrect: false,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF10233D),
                    labelStyle: const TextStyle(color: Color(0xFFB8C7D9)),
                    counterStyle: const TextStyle(color: Color(0xFF9EACC0)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0x3D9BB9D8))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFF6CEBFF), width: 1.5)),
                    errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFFF7B86))),
                    labelText: 'Kullanıcı adı',
                    prefixIcon: const Icon(Icons.person),
                    suffixText:
                        state.usernameChecking ? l10n.checking : null,
                    suffixIcon:
                        state.usernameAvailable && !state.usernameChecking
                            ? const Icon(
                                Icons.verified_outlined,
                                color: Colors.green,
                              )
                            : null,
                  ),
                ),
                SizedBox(height: UiSizes.height_20),
                TextFormField(
                  validator: (value) =>
                      value!.isNotEmpty ? null : l10n.enterValidDOB,
                  readOnly: true,
                  onTap: _chooseDate,
                  canRequestFocus: false,
                  controller: _dobController,
                  keyboardType: TextInputType.text,
                  autocorrect: false,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF10233D),
                    labelStyle: const TextStyle(color: Color(0xFFB8C7D9)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0x3D9BB9D8))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFF6CEBFF), width: 1.5)),
                    prefixIcon: const Icon(Icons.calendar_month_rounded),
                    labelText: l10n.dateOfBirth,
                  ),
                ),
                SizedBox(height: UiSizes.height_30),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.interestsOptional,
                        style: Theme.of(context).textTheme.titleMedium!
                            .copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: UiSizes.height_4),
                      Text(
                        l10n.interestsHint(Interest.maxSelectable),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: .68),
                          fontSize: UiSizes.size_13,
                        ),
                      ),
                      SizedBox(height: UiSizes.height_10),
                      InterestSelector(
                        selected: state.interests,
                        onToggle: (interest) => _toggleInterest(interest, l10n),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: UiSizes.height_40),
                SizedBox(
                  width: double.maxFinite,
                  child: ElevatedButton(
                    onPressed:
                        state.isLoading ? null : () async => _submit(l10n),
                    child: state.isLoading
                        ? Center(
                            child:
                                LoadingAnimationWidget.horizontalRotatingDots(
                              color: const Color(0xFF071326),
                              size: UiSizes.size_40,
                            ),
                          )
                        : Text(l10n.submit),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
