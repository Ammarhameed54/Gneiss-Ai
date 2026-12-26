import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/design/theme.dart';
import 'chat/chat_screen.dart';
import 'fold_nav_bar.dart';
import 'gallery/gallery_screen.dart';
import 'image_studio/image_studio_screen.dart';
import 'model_hub/models_screen.dart';

enum HomeTab { chat, studio, gallery, models }

class HomeTabController extends Notifier<HomeTab> {
  @override
  HomeTab build() => HomeTab.chat;
  void show(HomeTab tab) => state = tab;
}

final homeTabProvider = NotifierProvider<HomeTabController, HomeTab>(
  HomeTabController.new,
);

class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(homeTabProvider);
    // Tabs stay alive, so a hidden text field would keep the keyboard open.
    ref.listen(
      homeTabProvider,
      (_, _) => FocusManager.instance.primaryFocus?.unfocus(),
    );
    final minerals = Minerals.of(context);
    return Scaffold(
      body: IndexedStack(
        index: tab.index,
        children: const [
          ChatScreen(),
          ImageStudioScreen(),
          GalleryScreen(),
          ModelsScreen(),
        ],
      ),
      bottomNavigationBar: FoldNavBar(
        selected: tab.index,
        onSelected: (index) =>
            ref.read(homeTabProvider.notifier).show(HomeTab.values[index]),
        items: [
          FoldNavItem(
            Icons.chat_bubble_outline,
            Icons.chat_bubble,
            'Chat',
            minerals.kyanite,
          ),
          FoldNavItem(
            Icons.brush_outlined,
            Icons.brush,
            'Image',
            minerals.garnet,
          ),
          const FoldNavItem(
            Icons.photo_library_outlined,
            Icons.photo_library,
            'Gallery',
            Color(0xFFE9A897),
          ),
          const FoldNavItem(
            Icons.layers_outlined,
            Icons.layers,
            'Models',
            Color(0xFFD9A244),
          ),
        ],
      ),
    );
  }
}
