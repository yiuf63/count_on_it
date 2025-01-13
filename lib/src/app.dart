import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'sample_feature/sample_item_details_view.dart';
import 'sample_feature/sample_item_list_view.dart';
import 'settings/settings_controller.dart';
import 'settings/settings_view.dart';

/// The Widget that configures your application.
class MyApp extends StatelessWidget {
  const MyApp({
    super.key,
    required this.settingsController,
  });

  final SettingsController settingsController;

  @override
  Widget build(BuildContext context) {
    // Glue the SettingsController to the MaterialApp.
    //
    // The ListenableBuilder Widget listens to the SettingsController for changes.
    // Whenever the user updates their settings, the MaterialApp is rebuilt.
    return MaterialApp(
        // delete debug banner
        debugShowCheckedModeBanner: false,
        home: Scaffold(
            appBar: AppBar(
              centerTitle: true,
              title: Text('Bujo', style: TextStyle(color: Colors.black)),
            ),
            body: Container(
              child: Center(
                child: Text('Welcome to Bujo!'),
              ),
            )));
  }
}

class One extends StatelessWidget {
  const One({
    super.key,
    required this.settingsController,
  });
  final SettingsController settingsController;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        appBar: AppBar(
          title: Text("data"),
          backgroundColor: Colors.teal,
          elevation: 0,
          leading: Icon(Icons.menu),
          actions: [
            Icon(Icons.search),
            Icon(Icons.more_vert),
            IconButton(onPressed: () {}, icon: Icon(Icons.logout))
          ],
        ),
        backgroundColor: Colors.purple,
        body: Center(
          child: Container(
            height: 200,
            width: 200,
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.blue,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text("data"),
          ),
        ),
      ),
    );
  }
}

class Two extends StatelessWidget {
  const Two({
    super.key,
    required this.settingsController,
  });
  final SettingsController settingsController;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
          appBar: AppBar(
            title: Text("data"),
            backgroundColor: Colors.teal,
            elevation: 0,
            leading: Icon(Icons.menu),
            actions: [
              Icon(Icons.search),
              Icon(Icons.more_vert),
              IconButton(onPressed: () {}, icon: Icon(Icons.logout))
            ],
          ),
          backgroundColor: Colors.purple,
          body: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: Container(
                  height: 200,
                  width: 200,
                  color: Colors.blue,
                ),
              ),
              Expanded(
                child: Container(
                  height: 200,
                  color: Colors.green,
                ),
              ),
              Expanded(
                child: Container(
                  height: 200,
                  width: 200,
                  color: Colors.blue,
                ),
              )
            ],
          )),
    );
  }
}

class New extends StatelessWidget {
  const New({
    super.key,
    required this.settingsController,
  });
  final SettingsController settingsController;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
          appBar: AppBar(
            title: Text("data"),
            backgroundColor: Colors.teal,
            elevation: 0,
            leading: Icon(Icons.menu),
            actions: [
              Icon(Icons.search),
              Icon(Icons.more_vert),
              IconButton(onPressed: () {}, icon: Icon(Icons.logout))
            ],
          ),
          backgroundColor: Colors.purple,
          body: ListView(
            children: [
              Expanded(
                child: Container(
                  height: 400,
                  width: 200,
                  color: Colors.blue,
                ),
              ),
              Expanded(
                child: Container(
                  height: 400,
                  color: Colors.green,
                ),
              ),
              Expanded(
                child: Container(
                  height: 800,
                  width: 200,
                  color: Colors.blue,
                ),
              )
            ],
          )),
    );
  }
}
/// ListView GridView