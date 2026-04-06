import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

//import 'package:fluent_ui/fluent_ui.dart';  与上者不能共存
//import 'package:flutter/material.dart';
/*
想要用一种控件在不同平台表现不同似乎是不太可能
这个框架似乎更适合自己有UI风格的


 */
void main() {
  debugPrint("otherGallery");
  runApp(GalleryApp());
}

class GalleryApp extends StatelessWidget {
  const GalleryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      //theme: ThemeData.light(),
      title: 'Infinite List Sample',
      home: Scaffold(
          //backgroundColor: Colors.white,
          body: ButtonWidgets()),
    );
  }
}

class TextFieldWidgets extends StatelessWidget {
  const TextFieldWidgets({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      children: [
        SizedBox(
          height: 12,
        ),
        Text(
          'Default TextField',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        SizedBox(
          height: 8,
        ),
        TextField(),
        SizedBox(
          height: 16,
        ),
        Text(
          'Cupertino TextField',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        SizedBox(
          height: 8,
        ),
        CupertinoTextField(
          controller: TextEditingController(),
        ),
        SizedBox(
          height: 16,
        ),
        Text(
          'Outline TextField',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        SizedBox(
          height: 8,
        ),
        TextField(
          decoration: InputDecoration(
            border: OutlineInputBorder(),
            filled: true,
            labelText: 'Outline TextField',
            hintText: 'Outline Hint Text',
            prefixIcon: Icon(
              Icons.edit,
            ),
            suffixIcon: Icon(
              Icons.clear,
            ),
          ),
        ),
      ],
    );
  }
}

class ButtonWidgets extends StatelessWidget {
  const ButtonWidgets({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      children: [
        const SizedBox(
          height: 12,
        ),
        Text(
          'Simple button',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(
          height: 8,
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
              textStyle: const TextStyle(fontSize: 14)),
          onPressed: () {},
          child: const Text(
            'ElevatedButton',
          ),
        ),
        const SizedBox(
          height: 16,
        ),
        Text(
          'Button with Icon',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(
          height: 8,
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
              textStyle: const TextStyle(fontSize: 14)),
          onPressed: () {},
          icon: const Icon(Icons.abc),
          label: const Text(
            'ElevatedButton.icon',
          ),
        ),
        const SizedBox(
          height: 16,
        ),
        Text(
          'Outline Button',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(
          height: 8,
        ),
        OutlinedButton(
          style: ElevatedButton.styleFrom(
            foregroundColor: Colors.black87,
            textStyle: const TextStyle(fontSize: 14),
          ),
          onPressed: () {},
          child: const Text(
            'OutlinedButton',
          ),
        ),
        const SizedBox(
          height: 16,
        ),
        Text(
          'Outline Button with Icon',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(
          height: 8,
        ),
        OutlinedButton.icon(
          style: ElevatedButton.styleFrom(
            foregroundColor: Colors.black87,
            textStyle: const TextStyle(fontSize: 14),
          ),
          onPressed: () {},
          icon: const Icon(Icons.abc),
          label: const Text(
            'OutlinedButton.icon',
          ),
        ),
        const SizedBox(
          height: 16,
        ),
        Text(
          'Icon Button',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(
          height: 8,
        ),
        Center(
          child: IconButton(
            style: ElevatedButton.styleFrom(
              foregroundColor: Colors.black87,
              textStyle: const TextStyle(fontSize: 14),
            ),
            onPressed: () {},
            icon: const Icon(Icons.abc),
          ),
        ),
        const SizedBox(
          height: 16,
        ),
        Text(
          'Icon Button Filled',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(
          height: 8,
        ),
        Center(
          child: IconButton.filled(
            onPressed: () {},
            icon: const Icon(Icons.abc),
          ),
        ),
        const SizedBox(
          height: 16,
        ),
        Text(
          'Floating Action Button',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(
          height: 8,
        ),
        Center(
          child: FloatingActionButton(
            heroTag: 'FloatingActionButton',
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
        ),
        const SizedBox(
          height: 16,
        ),
        Text(
          'Floating Action Button Extended',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(
          height: 8,
        ),
        Center(
          child: FloatingActionButton.extended(
            heroTag: 'FloatingActionButton.extended',
            onPressed: () {},
            icon: const Icon(Icons.add),
            label: const Text('FloatingActionButton.extended'),
          ),
        ),
        const SizedBox(
          height: 16,
        ),
      ],
    );
  }
}
