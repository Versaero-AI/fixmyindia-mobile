/// Input validation shared by authentication forms and their tests.
bool isValidIndianMobile(String value) =>
    RegExp(r'^[6-9][0-9]{9}$').hasMatch(value.trim());

bool isValidOtp(String value) => RegExp(r'^[0-9]{6}$').hasMatch(value.trim());
