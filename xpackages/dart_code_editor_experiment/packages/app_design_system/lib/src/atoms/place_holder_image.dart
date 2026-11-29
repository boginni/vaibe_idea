import 'package:flutter/material.dart';
import 'package:app_assets/app_assets.dart';

class PlaceHolderImage extends StatelessWidget {
  const PlaceHolderImage({
    super.key,
    this.size,
  });

  final double? size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      AppAssetsResources.placeholderImagePng,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
}
