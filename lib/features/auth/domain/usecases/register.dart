import '../auth_repo.dart';
import '../../models/user_model.dart';

class RegisterUseCase {
  final AuthRepo repo;
  RegisterUseCase(this.repo);

  Future<UserModel> call({
    required String fullName,
    required String phone,
    required String pin,
    required String block,
    required String buildingNumber,
    required String apartment,
    String? otpProof,
    required bool analyticsConsentAccepted,
    String analyticsConsentVersion = 'analytics_v1',
  }) {
    return repo.register(
      fullName: fullName,
      phone: phone,
      pin: pin,
      block: block,
      buildingNumber: buildingNumber,
      apartment: apartment,
      otpProof: otpProof,
      analyticsConsentAccepted: analyticsConsentAccepted,
      analyticsConsentVersion: analyticsConsentVersion,
    );
  }
}
