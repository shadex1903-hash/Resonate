import 'package:image_picker/image_picker.dart';

/// Keeps platform media-picker calls out of presentation widgets.
class MediaPickerService {
  MediaPickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  Future<XFile?> pickVideo({required Duration maxDuration}) {
    return _picker.pickVideo(
      source: ImageSource.gallery,
      maxDuration: maxDuration,
    );
  }

  Future<XFile?> pickImage({
    int imageQuality = 88,
    double maxWidth = 1440,
  }) {
    return _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: imageQuality,
      maxWidth: maxWidth,
    );
  }
}
