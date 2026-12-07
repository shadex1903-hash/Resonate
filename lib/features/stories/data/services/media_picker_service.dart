import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

class PickedMedia {
  const PickedMedia({required this.path});
  final String path;
}

class MediaPickerService {
  MediaPickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  Future<PickedMedia?> pickVideo({required Duration maxDuration}) async {
    final file = await _picker.pickVideo(
      source: ImageSource.gallery,
      maxDuration: maxDuration,
    );
    return file == null ? null : PickedMedia(path: file.path);
  }

  Future<PickedMedia?> pickImage({
    int imageQuality = 88,
    double maxWidth = 1440,
  }) async {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: imageQuality,
      maxWidth: maxWidth,
    );
    return file == null ? null : PickedMedia(path: file.path);
  }
}

final mediaPickerServiceProvider = Provider<MediaPickerService>(
  (ref) => MediaPickerService(),
);
