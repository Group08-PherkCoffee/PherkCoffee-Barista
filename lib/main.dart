import 'package:flutter/material.dart';

import 'app/full_app.dart';
import 'rewards/data/reward_repository.dart';
import 'rewards/presentation/manage_rewards_page.dart';

void main() {
  const baseUrl = String.fromEnvironment(
    'PHERK_API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8080',
  );
  const sessionToken = String.fromEnvironment('PHERK_SESSION_TOKEN');
  runApp(
    PherkCoffeeApplication(
      baseUri: Uri.parse(baseUrl),
      initialToken: sessionToken.isEmpty ? null : sessionToken,
    ),
  );
}

class PherkCoffeeApp extends StatelessWidget {
  const PherkCoffeeApp({
    super.key,
    required this.repository,
    required this.cafeId,
    this.cafeName = 'Bloom & Bean',
  });

  final RewardRepository repository;
  final int cafeId;
  final String cafeName;

  @override
  Widget build(BuildContext context) {
    const coffee = Color(0xFF442B20);
    const terracotta = Color(0xFFA83F23);
    const cream = Color(0xFFF8F3EB);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'PherkCoffee — Manage rewards',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: cream,
        colorScheme: ColorScheme.fromSeed(
          seedColor: terracotta,
          primary: terracotta,
          secondary: coffee,
          surface: const Color(0xFFFFFCF7),
        ),
        textTheme: const TextTheme(
          displaySmall: TextStyle(
            fontFamily: 'Georgia',
            fontSize: 42,
            fontWeight: FontWeight.w700,
            color: coffee,
          ),
          headlineSmall: TextStyle(
            fontFamily: 'Georgia',
            fontWeight: FontWeight.w700,
            color: coffee,
          ),
          titleMedium: TextStyle(fontWeight: FontWeight.w700, color: coffee),
          bodyMedium: TextStyle(color: Color(0xFF674E43)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      home: ManageRewardsPage(
        repository: repository,
        cafeId: cafeId,
        cafeName: cafeName,
      ),
    );
  }
}
